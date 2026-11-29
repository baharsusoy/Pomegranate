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

  test('oturum: aynı gün aynı oturuma bir kez yazılır; başka oturuma ayrıca yazılır', () async {
    final db = await YerelDb.ac(factory: databaseFactoryFfi, yol: inMemoryDatabasePath);
    expect(await db.oturumEkle(k('1', '2026-11-29', 1)), isTrue);
    expect(await db.oturumEkle(k('1', '2026-11-29', 1)), isFalse);
    expect(await db.oturumEkle(k('1', '2026-11-29', 2)), isTrue);
    expect(await db.oturumEkle(k('2', '2026-11-29', 2)), isTrue);
    expect(await db.oturumEkle(k('1', '2026-11-30', 1)), isTrue);
    expect(await db.oturumSayilari(1, '2026-11-29'), {1: 1, 2: 2});
    expect(await db.oturumdakiler(1, '2026-11-29', 2), {'1', '2'});
    expect((await db.oturumKayitlari(1)).length, 4);
    await db.kapat();
  });

  test('v3 veritabanı v4e yükselir, eski veriler kalır, oturum tablosu eklenir', () async {
    final yol = inMemoryDatabasePath;
    // Önce v3 şemasıyla (oturum tablosu olmadan) açıp kapatmadan yükseltmeyi deneyemeyiz;
    // bu yüzden geçici dosya kullanılır.
    final dosya = '${(await databaseFactoryFfi.getDatabasesPath())}/yukseltme_test.db';
    await databaseFactoryFfi.deleteDatabase(dosya);
    final eski = await databaseFactoryFfi.openDatabase(dosya,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (d, _) async {
            await d.execute('CREATE TABLE dersler (ders_id INTEGER PRIMARY KEY, ders_kodu TEXT NOT NULL, ders_adi TEXT NOT NULL)');
            await d.insert('dersler', {'ders_id': 7, 'ders_kodu': 'BIL', 'ders_adi': 'Test'});
          },
        ));
    await eski.close();
    final db = await YerelDb.ac(factory: databaseFactoryFfi, yol: dosya);
    expect((await db.dersler()).single.dersId, 7);
    expect(await db.oturumEkle(k('1', '2026-11-29', 3)), isTrue);
    await db.kapat();
    await databaseFactoryFfi.deleteDatabase(dosya);
    expect(yol, isNotEmpty);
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
