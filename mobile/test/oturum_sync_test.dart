import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pomegranate_mobile/db/yerel_db.dart';
import 'package:pomegranate_mobile/kuyruk.dart';
import 'package:pomegranate_mobile/models/models.dart';
import 'package:pomegranate_mobile/sync/sync_uzak.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sahte_sunucu.dart';

/// Önceki sürümün (v5) veritabanını oluşturur: telefonlarda şu an duran şema.
Future<void> v5Olustur(String dosya, {required int dersId, required int o1, required int o2}) async {
  await databaseFactoryFfi.deleteDatabase(dosya);
  final bugun = DateTime.now();
  final dun = bugun.subtract(const Duration(days: 1));
  final db = await databaseFactoryFfi.openDatabase(dosya,
      options: OpenDatabaseOptions(
        version: 5,
        onCreate: (d, _) async {
          await d.execute('CREATE TABLE dersler (ders_id INTEGER PRIMARY KEY, ders_kodu TEXT NOT NULL, ders_adi TEXT NOT NULL)');
          await d.execute('CREATE TABLE ogrenciler (ogrenci_id INTEGER PRIMARY KEY, ogrenci_no TEXT NOT NULL UNIQUE, ad_soyad TEXT NOT NULL, yuz_veri TEXT)');
          await d.execute('''CREATE TABLE yoklamalar (id TEXT PRIMARY KEY, ders_id INTEGER NOT NULL, ders_kodu TEXT NOT NULL,
            ogrenci_no TEXT NOT NULL, ad_soyad TEXT NOT NULL, zaman TEXT NOT NULL, gun TEXT NOT NULL,
            senkron INTEGER NOT NULL DEFAULT 0, hata TEXT, UNIQUE (ders_id, ogrenci_no, gun))''');
          await d.execute('CREATE INDEX yoklama_senkron ON yoklamalar (senkron)');
          await d.execute('CREATE TABLE meta (anahtar TEXT PRIMARY KEY, deger TEXT)');
          await d.execute('''CREATE TABLE gecmis (yoklama_id INTEGER PRIMARY KEY, ders_id INTEGER NOT NULL, ders_kodu TEXT NOT NULL,
            ders_adi TEXT NOT NULL, ogrenci_id INTEGER NOT NULL, ogrenci_no TEXT NOT NULL, ad_soyad TEXT NOT NULL, tarih TEXT NOT NULL)''');
          await d.execute('CREATE INDEX gecmis_ders ON gecmis (ders_id, tarih)');
          await d.execute('CREATE INDEX gecmis_ogrenci ON gecmis (ogrenci_no)');
          await d.execute('CREATE TABLE ders_ogrenci (ders_id INTEGER NOT NULL, ogrenci_no TEXT NOT NULL, PRIMARY KEY (ders_id, ogrenci_no))');
          await d.execute('''CREATE TABLE oturumlar (ders_id INTEGER NOT NULL, ogrenci_no TEXT NOT NULL, ad_soyad TEXT NOT NULL,
            gun TEXT NOT NULL, oturum INTEGER NOT NULL, zaman TEXT NOT NULL, PRIMARY KEY (ders_id, ogrenci_no, gun, oturum))''');
          await d.execute('CREATE INDEX oturum_ders ON oturumlar (ders_id, gun)');
          await d.execute('''CREATE TABLE ogrenilen_vektorler (id INTEGER PRIMARY KEY AUTOINCREMENT, ogrenci_no TEXT NOT NULL,
            vektor TEXT NOT NULL, zaman TEXT NOT NULL)''');
          await d.execute('CREATE INDEX ogrenilen_ogrenci ON ogrenilen_vektorler (ogrenci_no)');

          await d.insert('dersler', {'ders_id': dersId, 'ders_kodu': 'BIL301', 'ders_adi': 'İşletim'});
          await d.insert('ogrenciler', {'ogrenci_id': o1, 'ogrenci_no': '2201', 'ad_soyad': 'Ali', 'yuz_veri': '{"v":1,"embeddings":[[1]]}'});
          await d.insert('ogrenciler', {'ogrenci_id': o2, 'ogrenci_no': '2202', 'ad_soyad': 'Can'});
          await d.insert('ders_ogrenci', {'ders_id': dersId, 'ogrenci_no': '2201'});
          await d.insert('ders_ogrenci', {'ders_id': dersId, 'ogrenci_no': '2202'});
          await d.insert('gecmis', {
            'yoklama_id': 1, 'ders_id': dersId, 'ders_kodu': 'BIL301', 'ders_adi': 'İşletim',
            'ogrenci_id': o1, 'ogrenci_no': '2201', 'ad_soyad': 'Ali', 'tarih': '2026-11-01',
          });
          Map<String, Object?> y(String id, String no, DateTime z, int senkron, {String? hata}) => {
                'id': id, 'ders_id': dersId, 'ders_kodu': 'BIL301', 'ogrenci_no': no, 'ad_soyad': no,
                'zaman': z.toIso8601String(), 'gun': isoTarih(z), 'senkron': senkron, 'hata': hata,
              };
          await d.insert('yoklamalar', y('a', '2201', bugun, 0)); // bekliyor (bugün)
          await d.insert('yoklamalar', y('b', '2202', dun, 0)); // bekliyor (dün)
          await d.insert('yoklamalar', y('c', '2201', dun, 1)); // gönderilmiş
          await d.insert('yoklamalar', y('d', '2202', DateTime(2026, 11, 2), 2, hata: 'Sunucu reddetti')); // reddedilmiş
          await d.insert('yoklamalar', y('e', '9999', bugun, 0)); // öğrencisi telefonda yok
          await d.insert('oturumlar', {'ders_id': dersId, 'ogrenci_no': '2201', 'ad_soyad': 'Ali', 'gun': isoTarih(bugun), 'oturum': 1, 'zaman': bugun.toIso8601String()});
          await d.insert('oturumlar', {'ders_id': dersId, 'ogrenci_no': '2202', 'ad_soyad': 'Can', 'gun': '2026-11-20', 'oturum': 3, 'zaman': '2026-11-20T10:00:00'});
          await d.insert('ogrenilen_vektorler', {'ogrenci_no': '2201', 'vektor': '[0.1,0.2]', 'zaman': 'z'});
          await d.insert('meta', {'anahtar': 'son_cekim', 'deger': bugun.toIso8601String()});
          await d.insert('meta', {'anahtar': 'oturum_bitti:$dersId:2026-11-20', 'deger': '3'});
        },
      ));
  await db.close();
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('v5 → v6: veriler taşınır, gönderilmemiş yoklamalar kaybolmaz, sonra sunucuya gider', () async {
    final s = SahteSunucu();
    final dersId = s.dersVer('BIL301', 'İşletim');
    final o1 = s.ogrenciVer('2201', 'Ali');
    final o2 = s.ogrenciVer('2202', 'Can');
    s.kayitlar[(dersId, o1)] = 1;
    s.kayitlar[(dersId, o2)] = 2;

    final dosya = p.join(await databaseFactoryFfi.getDatabasesPath(), 'v5_tasima_test.db');
    await v5Olustur(dosya, dersId: dersId, o1: o1, o2: o2);
    final db = await YerelDb.ac(factory: databaseFactoryFfi, yol: dosya);

    expect((await db.dersler()).single.dersKodu, 'BIL301');
    expect((await db.ogrenciler()).map((o) => o.ogrenciNo), ['2201', '2202']);
    expect((await db.dersOgrencileri(dersId)).length, 2);
    expect((await db.ogrenilenler())['2201']!.single, [0.1, 0.2]);
    expect(await db.metaOku('son_cekim'), isNull, reason: 'ilk açılışta tam senkron istensin');
    expect(await db.metaOku('oturum_bitti:$dersId:2026-11-20'), '3');

    // Bekleyen 2 yoklama: gün başına bir (kapalı) oturum + yoklama, sonra oturumlar kapatılır.
    final bekleyen = await db.islemler();
    expect(bekleyen.map((i) => i.tur), ['oturum_ac', 'yoklama', 'oturum_ac', 'yoklama', 'oturum_kapat', 'oturum_kapat']);
    final liste = await db.kayitlar(dersId: dersId);
    expect(liste.length, 2);
    expect(liste.every((k) => k.bekliyor), isTrue);
    // Reddedilmiş + öğrencisi olmayan kayıt: listede görünür, gönderilmez.
    final red = await db.islemler(durum: 2);
    expect(red.length, 2);
    expect(red.map((r) => r.veri['ogrenciNo']).toSet(), {'2202', '9999'});
    // Başta/ortada/sonda arşivi Excel'de kalır.
    final ex = await db.oturumKayitlari(dersId);
    expect(ex.map((x) => '${x.ogrenciNo}|${x.gun}|${x.oturum}'), contains('2202|2026-11-20|3'));
    // Eski tablolar gitti.
    final tablolar = (await db.ham.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'")).map((r) => r['name']).toSet();
    expect(tablolar.intersection({'gecmis', 'yoklamalar', 'oturumlar', 'v5_dersler'}), isEmpty);
    expect(tablolar, containsAll(['hocalar', 'dersler', 'ogrenciler', 'ders_ogrenci', 'yoklama_oturumlari', 'yoklama']));

    // Senkron: iki gün için iki oturum, iki yoklama; oturumlar kapalı.
    final api = SahteApi(s);
    final g = await Senkron(api, db).gonder();
    expect((g.gonderilen, g.reddedilen, g.ertelenen), (6, 0, 0));
    expect(s.oturumlar.length, 2);
    expect(s.oturumlar.values.every((o) => !o.acik && o.baslik == 'Gezici yoklama (telefon)'), isTrue);
    expect(s.yoklamalar.values.map((y) => y.tarih).toSet(),
        {isoTarih(DateTime.now()), isoTarih(DateTime.now().subtract(const Duration(days: 1)))});
    await Senkron(api, db).cek();
    final sonra = await db.kayitlar(dersId: dersId);
    expect(sonra.length, 2);
    expect(sonra.every((k) => !k.bekliyor && k.yoklamaId > 0), isTrue);
    await db.kapat();
    await databaseFactoryFfi.deleteDatabase(dosya);
  });

  test('eski tek dosya (pomegranate.db) ilk giriş yapan hocaya bir kez taşınır, yedeği alınır', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = await databaseFactoryFfi.getDatabasesPath();
    for (final f in ['pomegranate.db', 'pomegranate_v5_yedek.db', 'pomegranate_h1.db', 'pomegranate_h2.db']) {
      await databaseFactoryFfi.deleteDatabase(p.join(dir, f));
    }
    await v5Olustur(p.join(dir, 'pomegranate.db'), dersId: 7, o1: 11, o2: 12);
    final k = YoklamaKuyrugu.instance;

    await k.yukle(hoca: Hoca(hocaId: 1, adSoyad: 'Ayşe', kullaniciAdi: 'ayse'), factory: databaseFactoryFfi);
    expect(File(p.join(dir, 'pomegranate_v5_yedek.db')).existsSync(), isTrue);
    expect((await k.dersler()).single.dersId, 7);
    expect(k.bekleyenSayisi, 6);
    expect(k.reddedilen.length, 2);

    // Başka hoca: boş veritabanı, taşıma tekrar olmaz.
    await k.yukle(hoca: Hoca(hocaId: 2, adSoyad: 'Mehmet', kullaniciAdi: 'mehmet'), factory: databaseFactoryFfi);
    expect(await k.dersler(), isEmpty);
    expect(k.bekleyenSayisi, 0);

    // İlk hoca geri gelince verisi duruyor.
    await k.yukle(hoca: Hoca(hocaId: 1, adSoyad: 'Ayşe', kullaniciAdi: 'ayse'), factory: databaseFactoryFfi);
    expect(k.bekleyenSayisi, 6);
    await k.kapat();
  });
}
