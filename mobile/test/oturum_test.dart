import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/db/yerel_db.dart';
import 'package:pomegranate_mobile/models/models.dart';
import 'package:pomegranate_mobile/rapor/oturum_excel.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  OturumKaydi k(String no, String gun, int oturum, {String ad = 'Ali Veli'}) =>
      OturumKaydi(dersId: 1, ogrenciNo: no, adSoyad: ad, gun: gun, oturum: oturum, zaman: DateTime(2026, 11, 29, 9, 5));

  test('oturum: aynı gün aynı oturuma bir kez yazılır; başka oturuma ayrıca yazılır; Excel kayıtları doğru', () async {
    final db = await YerelDb.ac(factory: databaseFactoryFfi, yol: inMemoryDatabasePath);
    final ders = await db.dersEkle('BIL', 'Test');
    final o1 = await db.ogrenciEkle('1', 'Ali Veli', null);
    final o2 = await db.ogrenciEkle('2', 'Can Su', null);
    final gun1 = DateTime(2026, 11, 29, 9, 5), gun2 = DateTime(2026, 11, 30, 9, 5);
    expect(await db.oturumaYaz(ders, o1, 1, zaman: gun1), isTrue);
    expect(await db.oturumaYaz(ders, o1, 1, zaman: gun1), isFalse);
    expect(await db.oturumaYaz(ders, o1, 2, zaman: gun1), isTrue);
    expect(await db.oturumaYaz(ders, o2, 2, zaman: gun1), isTrue);
    expect(await db.oturumaYaz(ders, o1, 1, zaman: gun2), isTrue);
    expect(await db.oturumSayilari(ders.dersId, '2026-11-29'), {1: 1, 2: 2});
    expect(await db.oturumdakiler(ders.dersId, '2026-11-29', 2), {'1', '2'});
    final ex = await db.oturumKayitlari(ders.dersId);
    expect(ex.map((x) => '${x.ogrenciNo}|${x.gun}|${x.oturum}'),
        ['1|2026-11-29|1', '1|2026-11-29|2', '2|2026-11-29|2', '1|2026-11-30|1']);
    // Derste aynı anda tek açık oturum.
    final acik = await db.ham.query('yoklama_oturumlari', where: "durum = 'OPEN'");
    expect(acik.length, 1);
    expect(acik.single['tarih'], '2026-11-30');
    // Listede öğrenci/gün başına tek satır, oturum başlıklarıyla.
    final l = await db.kayitlar(dersId: ders.dersId, gun: gun1);
    expect(l.length, 2);
    expect(l.firstWhere((x) => x.ogrenciNo == '1').oturumlar.toSet(), {'Başta', 'Ortada'});
    await db.kapat();
  });

  test('şema Postgres kısıtlarını uygular: tek açık oturum, CHECK, unique, CASCADE', () async {
    final db = await YerelDb.ac(factory: databaseFactoryFfi, yol: inMemoryDatabasePath);
    final h = db.ham;
    await h.insert('dersler', {'ders_id': 1, 'ders_kodu': 'A', 'ders_adi': 'A'});
    await h.insert('ogrenciler', {'ogrenci_id': 1, 'ogrenci_no': '1', 'ogrenci_ad_soyad': 'X'});
    await h.insert('yoklama_oturumlari', {'oturum_id': 1, 'ders_id': 1, 'tarih': '2026-12-01', 'durum': 'OPEN', 'olusturma_zamani': 'z'});
    // Aynı derste ikinci açık oturum olmaz.
    expect(() => h.insert('yoklama_oturumlari', {'oturum_id': 2, 'ders_id': 1, 'tarih': '2026-12-01', 'durum': 'OPEN', 'olusturma_zamani': 'z'}),
        throwsA(isA<DatabaseException>()));
    // durum yalnızca OPEN/CLOSED.
    expect(() => h.insert('yoklama_oturumlari', {'oturum_id': 3, 'ders_id': 1, 'tarih': '2026-12-01', 'durum': 'X', 'olusturma_zamani': 'z'}),
        throwsA(isA<DatabaseException>()));
    // Ders kodu ve öğrenci no tekil.
    expect(() => h.insert('dersler', {'ders_id': 2, 'ders_kodu': 'A', 'ders_adi': 'B'}), throwsA(isA<DatabaseException>()));
    expect(() => h.insert('ogrenciler', {'ogrenci_id': 2, 'ogrenci_no': '1', 'ogrenci_ad_soyad': 'Y'}), throwsA(isA<DatabaseException>()));
    // Var olmayan derse oturum açılamaz (FK).
    expect(() => h.insert('yoklama_oturumlari', {'oturum_id': 4, 'ders_id': 99, 'tarih': '2026-12-01', 'durum': 'CLOSED', 'olusturma_zamani': 'z'}),
        throwsA(isA<DatabaseException>()));
    // Aynı oturumda aynı öğrenci bir kez.
    final y = {'yoklama_id': 1, 'oturum_id': 1, 'ders_id': 1, 'ogrenci_id': 1, 'tarih': '2026-12-01', 'kayit_zamani': 'z'};
    await h.insert('yoklama', y);
    expect(() => h.insert('yoklama', {...y, 'yoklama_id': 2}), throwsA(isA<DatabaseException>()));
    // Ders silinince oturum ve yoklama da gider (CASCADE).
    await h.delete('dersler');
    expect(await h.query('yoklama_oturumlari'), isEmpty);
    expect(await h.query('yoklama'), isEmpty);
    await db.kapat();
  });

  test('öğrenilen vektörler: öğrenci başına en yeni 5 tanesi kalır', () async {
    final db = await YerelDb.ac(factory: databaseFactoryFfi, yol: inMemoryDatabasePath);
    for (var i = 0; i < 7; i++) {
      await db.ogrenilenEkle('1', [i.toDouble(), 0]);
    }
    await db.ogrenilenEkle('2', [9, 9]);
    final m = await db.ogrenilenler();
    expect(m['1']!.map((v) => v.first), [2, 3, 4, 5, 6]);
    expect(m['2']!.single, [9, 9]);
    await db.kapat();
  });

  test('Excel: Özet + 3 oturum sayfası, x/3 ve toplam doğru', () {
    final ders = Ders(dersId: 1, dersKodu: 'BIL101', dersAdi: 'Programlama');
    final kayitlar = [
      k('1', '2026-11-29', 1, ad: 'Zeynep Şahin'),
      k('1', '2026-11-29', 2, ad: 'Zeynep Şahin'),
      k('1', '2026-11-29', 3, ad: 'Zeynep Şahin'),
      k('2', '2026-11-29', 1, ad: 'Çağrı Ak'),
    ];
    final ogrenciler = [
      Ogrenci(ogrenciId: 3, ogrenciNo: '3', adSoyad: 'Ahmet Can'), // hiç görülmedi ama satırda olmalı
    ];
    final bytes = oturumExceli(ders: ders, kayitlar: kayitlar, ogrenciler: ogrenciler);
    final e = Excel.decodeBytes(bytes);
    expect(e.tables.keys.toSet(), {'Özet', 'Oturum 1', 'Oturum 2', 'Oturum 3'});

    String hucre(String sayfa, int sutun, int satir) =>
        e[sayfa].cell(CellIndex.indexByColumnRow(columnIndex: sutun, rowIndex: satir)).value.toString();

    final ozet = e['Özet'];
    expect(ozet.maxRows, 4); // başlık + 3 öğrenci
    // Türkçe sıralama: Ahmet, Çağrı, Zeynep
    expect(hucre('Özet', 1, 1), 'Ahmet Can');
    expect(hucre('Özet', 1, 2), 'Çağrı Ak');
    expect(hucre('Özet', 1, 3), 'Zeynep Şahin');
    expect(hucre('Özet', 2, 0), '29.11.2026');
    expect(hucre('Özet', 2, 3), '3/3');
    expect(hucre('Özet', 2, 2), '1/3');
    expect(hucre('Özet', 2, 1), '0/3');
    expect(hucre('Özet', 3, 3), '3/3'); // toplam
    expect(hucre('Özet', 4, 3), '100');
    expect(hucre('Oturum 2', 2, 2), ''); // Çağrı 2. oturumda yok
    expect(hucre('Oturum 2', 2, 3), startsWith('✓'));
  });
}
