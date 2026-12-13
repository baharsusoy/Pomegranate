import 'dart:convert';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/models.dart';

/// Telefondaki SQLite veritabanı (pomegranate.db).
///
/// Sunucunun (Postgres) küçük bir kopyası: dersler, öğrenciler (yüz vektörleriyle), sunucudaki
/// yoklama geçmişi ve telefonda alınıp henüz sunucuya gitmemiş yoklamalar. Ekranlar yalnızca
/// buradan okur; sunucuyla sadece sync konuşur.
class YerelDb {
  YerelDb._(this._db);
  final Database _db;

  static const surum = 5;

  /// [factory] ve [yol] testler için (sqflite_common_ffi + inMemoryDatabasePath).
  static Future<YerelDb> ac({DatabaseFactory? factory, String? yol}) async {
    final f = factory ?? databaseFactory;
    final dosya = yol ?? p.join(await f.getDatabasesPath(), 'pomegranate.db');
    final db = await f.openDatabase(
      dosya,
      options: OpenDatabaseOptions(version: surum, onCreate: _olustur, onUpgrade: _yukselt),
    );
    return YerelDb._(db);
  }

  static Future<void> _olustur(Database db, int _) async {
    final b = db.batch();
    b.execute('''
      CREATE TABLE dersler (
        ders_id   INTEGER PRIMARY KEY,
        ders_kodu TEXT NOT NULL,
        ders_adi  TEXT NOT NULL
      )''');
    b.execute('''
      CREATE TABLE ogrenciler (
        ogrenci_id INTEGER PRIMARY KEY,
        ogrenci_no TEXT NOT NULL UNIQUE,
        ad_soyad   TEXT NOT NULL,
        yuz_veri   TEXT
      )''');
    // id: telefonda üretilen UUID. Aynı kayıt iki kez gönderilse bile sunucu çift kayıt açmasın diye.
    // senkron: 0 = sunucuya gitmedi, 1 = gitti.
    b.execute('''
      CREATE TABLE yoklamalar (
        id          TEXT PRIMARY KEY,
        ders_id     INTEGER NOT NULL,
        ders_kodu   TEXT NOT NULL,
        ogrenci_no  TEXT NOT NULL,
        ad_soyad    TEXT NOT NULL,
        zaman       TEXT NOT NULL,
        gun         TEXT NOT NULL,
        senkron     INTEGER NOT NULL DEFAULT 0,
        hata        TEXT,
        UNIQUE (ders_id, ogrenci_no, gun)
      )''');
    b.execute('CREATE INDEX yoklama_senkron ON yoklamalar (senkron)');
    b.execute('CREATE TABLE meta (anahtar TEXT PRIMARY KEY, deger TEXT)');
    _gecmisTablosu(b);
    _dersOgrenciTablosu(b);
    _oturumTablosu(b);
    _ogrenilenTablosu(b);
    await b.commit(noResult: true);
  }

  static Future<void> _yukselt(Database db, int eski, int yeni) async {
    final b = db.batch();
    if (eski < 2) _gecmisTablosu(b);
    if (eski < 3) _dersOgrenciTablosu(b);
    if (eski < 4) _oturumTablosu(b);
    if (eski < 5) _ogrenilenTablosu(b);
    await b.commit(noResult: true);
  }

  /// v5: hocanın yoklamada onayladığı yüzlerin canlı görüntü vektörleri (fotoğraf değil).
  /// YALNIZCA TELEFONDA; tanıma bunları kayıttaki vektörlere ekler, böylece canlı görüntüye uyum artar.
  static void _ogrenilenTablosu(Batch b) {
    b.execute('''
      CREATE TABLE ogrenilen_vektorler (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        ogrenci_no TEXT NOT NULL,
        vektor     TEXT NOT NULL,
        zaman      TEXT NOT NULL
      )''');
    b.execute('CREATE INDEX ogrenilen_ogrenci ON ogrenilen_vektorler (ogrenci_no)');
  }

  /// v4: bir dersteki oturumlar (başta / ortada / sonda). YALNIZCA TELEFONDA tutulur, sunucuya
  /// gönderilmez (backend değişmiyor); dışarıya Excel olarak aktarılır.
  static void _oturumTablosu(Batch b) {
    b.execute('''
      CREATE TABLE oturumlar (
        ders_id    INTEGER NOT NULL,
        ogrenci_no TEXT NOT NULL,
        ad_soyad   TEXT NOT NULL,
        gun        TEXT NOT NULL,
        oturum     INTEGER NOT NULL,
        zaman      TEXT NOT NULL,
        PRIMARY KEY (ders_id, ogrenci_no, gun, oturum)
      )''');
    b.execute('CREATE INDEX oturum_ders ON oturumlar (ders_id, gun)');
  }

  /// v3: hangi öğrenci hangi derse kayıtlı (sync'te ders ders yenilenir).
  static void _dersOgrenciTablosu(Batch b) {
    b.execute('''
      CREATE TABLE ders_ogrenci (
        ders_id    INTEGER NOT NULL,
        ogrenci_no TEXT NOT NULL,
        PRIMARY KEY (ders_id, ogrenci_no)
      )''');
  }

  /// v2: sunucudaki yoklamaların kopyası (sync'te ders ders yenilenir).
  static void _gecmisTablosu(Batch b) {
    b.execute('''
      CREATE TABLE gecmis (
        yoklama_id INTEGER PRIMARY KEY,
        ders_id    INTEGER NOT NULL,
        ders_kodu  TEXT NOT NULL,
        ders_adi   TEXT NOT NULL,
        ogrenci_id INTEGER NOT NULL,
        ogrenci_no TEXT NOT NULL,
        ad_soyad   TEXT NOT NULL,
        tarih      TEXT NOT NULL
      )''');
    b.execute('CREATE INDEX gecmis_ders ON gecmis (ders_id, tarih)');
    b.execute('CREATE INDEX gecmis_ogrenci ON gecmis (ogrenci_no)');
  }

  Future<void> kapat() => _db.close();

  // ---------- Dersler / öğrenciler (sunucudan gelen kopya) ----------

  /// Listeyi olduğu gibi yazar: sunucuda silinmiş olanlar telefondan da silinir.
  Future<void> dersleriYaz(List<Ders> l) => _db.transaction((t) async {
        await t.delete('dersler');
        final b = t.batch();
        for (final d in l) {
          b.insert('dersler', {'ders_id': d.dersId, 'ders_kodu': d.dersKodu, 'ders_adi': d.dersAdi});
        }
        await b.commit(noResult: true);
      });

  Future<List<Ders>> dersler() async => (await _db.query('dersler', orderBy: 'ders_kodu'))
      .map((r) => Ders(dersId: r['ders_id'] as int, dersKodu: r['ders_kodu'] as String, dersAdi: r['ders_adi'] as String))
      .toList();

  Future<void> dersYaz(Ders d) => _db.insert(
        'dersler',
        {'ders_id': d.dersId, 'ders_kodu': d.dersKodu, 'ders_adi': d.dersAdi},
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  /// Dersi ve ona ait geçmiş/bekleyen yoklamaları telefondan siler.
  Future<void> dersSil(int dersId) => _db.transaction((t) async {
        await t.delete('dersler', where: 'ders_id = ?', whereArgs: [dersId]);
        await t.delete('gecmis', where: 'ders_id = ?', whereArgs: [dersId]);
        await t.delete('yoklamalar', where: 'ders_id = ?', whereArgs: [dersId]);
        await t.delete('ders_ogrenci', where: 'ders_id = ?', whereArgs: [dersId]);
      });

  Future<void> ogrencileriYaz(List<Ogrenci> l) => _db.transaction((t) async {
        await t.delete('ogrenciler');
        final b = t.batch();
        for (final o in l) {
          b.insert(
            'ogrenciler',
            {'ogrenci_id': o.ogrenciId, 'ogrenci_no': o.ogrenciNo, 'ad_soyad': o.adSoyad, 'yuz_veri': o.yuzVeri},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await b.commit(noResult: true);
      });

  Future<List<Ogrenci>> ogrenciler() async => (await _db.query('ogrenciler', orderBy: 'ad_soyad'))
      .map((r) => Ogrenci(
            ogrenciId: r['ogrenci_id'] as int,
            ogrenciNo: r['ogrenci_no'] as String,
            adSoyad: r['ad_soyad'] as String,
            yuzVeri: r['yuz_veri'] as String?,
          ))
      .toList();

  Future<Ogrenci?> ogrenci(String no) async {
    final r = await _db.query('ogrenciler', where: 'ogrenci_no = ?', whereArgs: [no]);
    if (r.isEmpty) return null;
    return Ogrenci(
      ogrenciId: r.first['ogrenci_id'] as int,
      ogrenciNo: r.first['ogrenci_no'] as String,
      adSoyad: r.first['ad_soyad'] as String,
      yuzVeri: r.first['yuz_veri'] as String?,
    );
  }

  Future<void> ogrenciYaz(Ogrenci o) => _db.transaction((t) async {
        // Aynı numarayla farklı id'li eski bir satır varsa önce o gitsin (UNIQUE ogrenci_no).
        await t.delete('ogrenciler', where: 'ogrenci_no = ? AND ogrenci_id <> ?', whereArgs: [o.ogrenciNo, o.ogrenciId]);
        await t.insert(
          'ogrenciler',
          {'ogrenci_id': o.ogrenciId, 'ogrenci_no': o.ogrenciNo, 'ad_soyad': o.adSoyad, 'yuz_veri': o.yuzVeri},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await t.update('gecmis', {'ad_soyad': o.adSoyad}, where: 'ogrenci_no = ?', whereArgs: [o.ogrenciNo]);
      });

  /// Öğrenciyi ve ona ait geçmiş/bekleyen yoklamaları telefondan siler.
  Future<void> ogrenciSil(String no) => _db.transaction((t) async {
        await t.delete('ogrenciler', where: 'ogrenci_no = ?', whereArgs: [no]);
        await t.delete('gecmis', where: 'ogrenci_no = ?', whereArgs: [no]);
        await t.delete('yoklamalar', where: 'ogrenci_no = ?', whereArgs: [no]);
        await t.delete('ders_ogrenci', where: 'ogrenci_no = ?', whereArgs: [no]);
      });

  // ---------- Derse kayıtlı öğrenciler ----------

  /// Bir dersin kayıtlı öğrencilerini sunucudan gelen listeyle değiştirir.
  Future<void> dersOgrencileriYaz(int dersId, List<String> nolar) => _db.transaction((t) async {
        await t.delete('ders_ogrenci', where: 'ders_id = ?', whereArgs: [dersId]);
        final b = t.batch();
        for (final no in nolar) {
          b.insert('ders_ogrenci', {'ders_id': dersId, 'ogrenci_no': no}, conflictAlgorithm: ConflictAlgorithm.ignore);
        }
        await b.commit(noResult: true);
      });

  /// Derse kayıtlı öğrenciler (telefonda bilinen öğrencilerle eşleşenler).
  Future<List<Ogrenci>> dersOgrencileri(int dersId) async => (await _db.rawQuery('''
        SELECT o.* FROM ogrenciler o JOIN ders_ogrenci x ON x.ogrenci_no = o.ogrenci_no
         WHERE x.ders_id = ? ORDER BY o.ad_soyad''', [dersId]))
      .map((r) => Ogrenci(
            ogrenciId: r['ogrenci_id'] as int,
            ogrenciNo: r['ogrenci_no'] as String,
            adSoyad: r['ad_soyad'] as String,
            yuzVeri: r['yuz_veri'] as String?,
          ))
      .toList();

  Future<void> dersOgrenciEkle(int dersId, String no) =>
      _db.insert('ders_ogrenci', {'ders_id': dersId, 'ogrenci_no': no}, conflictAlgorithm: ConflictAlgorithm.ignore);

  Future<void> dersOgrenciSil(int dersId, String no) =>
      _db.delete('ders_ogrenci', where: 'ders_id = ? AND ogrenci_no = ?', whereArgs: [dersId, no]);

  // ---------- Sunucudaki yoklama geçmişinin kopyası ----------

  /// Bir dersin geçmişini sunucudan gelen listeyle değiştirir.
  Future<void> gecmisYaz(int dersId, List<YoklamaKaydi> l) => _db.transaction((t) async {
        await t.delete('gecmis', where: 'ders_id = ?', whereArgs: [dersId]);
        final b = t.batch();
        for (final k in l) {
          b.insert(
            'gecmis',
            {
              'yoklama_id': k.yoklamaId,
              'ders_id': k.dersId,
              'ders_kodu': k.dersKodu,
              'ders_adi': k.dersAdi,
              'ogrenci_id': k.ogrenciId,
              'ogrenci_no': k.ogrenciNo,
              'ad_soyad': k.adSoyad,
              'tarih': isoTarih(k.tarih),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await b.commit(noResult: true);
      });

  /// Sunucuda artık olmayan derslerin geçmişini temizler.
  Future<void> sahipsizGecmisiSil() async {
    await _db.delete('gecmis', where: 'ders_id NOT IN (SELECT ders_id FROM dersler)');
    await _db.delete('ders_ogrenci', where: 'ders_id NOT IN (SELECT ders_id FROM dersler)');
  }

  Future<void> gecmisKaydiSil(int yoklamaId) => _db.delete('gecmis', where: 'yoklama_id = ?', whereArgs: [yoklamaId]);

  /// Ekranların gösterdiği yoklama listesi: sunucudaki geçmiş + telefonda alınmış ama sunucu
  /// kopyasında henüz görünmeyen kayıtlar (bekleyenler `bekliyor = true`). Reddedilenler hariç.
  Future<List<YoklamaKaydi>> kayitlar({int? dersId, String? ogrenciNo, DateTime? gun}) async {
    final gw = <String>[], yw = <String>[];
    final ga = <Object?>[], ya = <Object?>[];
    if (dersId != null) {
      gw.add('g.ders_id = ?');
      ga.add(dersId);
      yw.add('y.ders_id = ?');
      ya.add(dersId);
    }
    if (ogrenciNo != null) {
      gw.add('g.ogrenci_no = ?');
      ga.add(ogrenciNo);
      yw.add('y.ogrenci_no = ?');
      ya.add(ogrenciNo);
    }
    if (gun != null) {
      gw.add('g.tarih = ?');
      ga.add(isoTarih(gun));
      yw.add('y.gun = ?');
      ya.add(isoTarih(gun));
    }
    String w(List<String> l) => l.isEmpty ? '' : ' AND ${l.join(' AND ')}';
    final r = await _db.rawQuery('''
      SELECT g.yoklama_id, g.ogrenci_id, g.ogrenci_no, g.ad_soyad, g.ders_id, g.ders_kodu, g.ders_adi,
             g.tarih, NULL AS yerel_id, 0 AS bekliyor
        FROM gecmis g WHERE 1 = 1${w(gw)}
      UNION ALL
      SELECT 0, COALESCE(o.ogrenci_id, 0), y.ogrenci_no, y.ad_soyad, y.ders_id, y.ders_kodu,
             COALESCE(d.ders_adi, ''), y.gun, y.id, CASE WHEN y.senkron = 0 THEN 1 ELSE 0 END
        FROM yoklamalar y
        LEFT JOIN ogrenciler o ON o.ogrenci_no = y.ogrenci_no
        LEFT JOIN dersler d ON d.ders_id = y.ders_id
       WHERE y.senkron IN (0, 1)${w(yw)}
         AND NOT EXISTS (SELECT 1 FROM gecmis x
                          WHERE x.ders_id = y.ders_id AND x.ogrenci_no = y.ogrenci_no AND x.tarih = y.gun)
      ORDER BY 8 DESC, 4
    ''', [...ga, ...ya]);
    return r
        .map((m) => YoklamaKaydi(
              yoklamaId: m['yoklama_id'] as int,
              ogrenciId: m['ogrenci_id'] as int,
              ogrenciNo: m['ogrenci_no'] as String,
              adSoyad: m['ad_soyad'] as String,
              dersId: m['ders_id'] as int,
              dersKodu: m['ders_kodu'] as String,
              dersAdi: m['ders_adi'] as String,
              tarih: DateTime.parse(m['tarih'] as String),
              yerelId: m['yerel_id'] as String?,
              bekliyor: (m['bekliyor'] as int) == 1,
            ))
        .toList();
  }

  // ---------- Yoklamalar ----------

  /// Aynı gün aynı ders/öğrenci zaten varsa eklemez, false döner.
  Future<bool> yoklamaEkle(YerelYoklama y) async {
    final n = await _db.insert('yoklamalar', y.toRow(), conflictAlgorithm: ConflictAlgorithm.ignore);
    return n != 0;
  }

  Future<List<YerelYoklama>> bekleyenler() async =>
      (await _db.query('yoklamalar', where: 'senkron = 0', orderBy: 'zaman')).map(YerelYoklama.fromRow).toList();

  Future<void> gonderildiIsaretle(Iterable<String> idler) async {
    final b = _db.batch();
    for (final id in idler) {
      b.update('yoklamalar', {'senkron': 1, 'hata': null}, where: 'id = ?', whereArgs: [id]);
    }
    await b.commit(noResult: true);
  }

  /// Sunucunun reddettiği kayıt (ör. öğrenci silinmiş). Tekrar denenmez ama telefonda görünür kalır.
  Future<void> hataYaz(String id, String mesaj) =>
      _db.update('yoklamalar', {'senkron': 2, 'hata': mesaj}, where: 'id = ?', whereArgs: [id]);

  Future<List<YerelYoklama>> reddedilenler() async =>
      (await _db.query('yoklamalar', where: 'senkron = 2', orderBy: 'zaman')).map(YerelYoklama.fromRow).toList();

  Future<int> yoklamaSil(Iterable<String> idler) async {
    var n = 0;
    for (final id in idler) {
      n += await _db.delete('yoklamalar', where: 'id = ?', whereArgs: [id]);
    }
    return n;
  }

  /// Gönderilmiş kayıtlar telefonda bir süre tutulur, sonra temizlenir.
  Future<int> eskiGonderilenleriSil({Duration sure = const Duration(days: 30)}) => _db.delete(
        'yoklamalar',
        where: 'senkron = 1 AND zaman < ?',
        whereArgs: [DateTime.now().subtract(sure).toIso8601String()],
      );

  // ---------- Meta (son sync zamanı vb.) ----------

  // ---------- Öğrenilen vektörler (yalnızca telefonda) ----------

  /// Öğrenciye canlı görüntü vektörü ekler; öğrenci başına en yeni [enFazla] tanesi kalır.
  Future<void> ogrenilenEkle(String ogrenciNo, List<double> vektor, {int enFazla = 5}) => _db.transaction((t) async {
        await t.insert('ogrenilen_vektorler', {
          'ogrenci_no': ogrenciNo,
          'vektor': jsonEncode(vektor),
          'zaman': DateTime.now().toIso8601String(),
        });
        await t.rawDelete('''
          DELETE FROM ogrenilen_vektorler WHERE ogrenci_no = ? AND id NOT IN (
            SELECT id FROM ogrenilen_vektorler WHERE ogrenci_no = ? ORDER BY id DESC LIMIT ?)''', [ogrenciNo, ogrenciNo, enFazla]);
      });

  /// Öğrenci no → öğrenilen vektörler.
  Future<Map<String, List<List<double>>>> ogrenilenler() async {
    final m = <String, List<List<double>>>{};
    for (final r in await _db.query('ogrenilen_vektorler', orderBy: 'id')) {
      try {
        final v = (jsonDecode(r['vektor'] as String) as List).map((x) => (x as num).toDouble()).toList();
        (m[r['ogrenci_no'] as String] ??= []).add(v);
      } catch (_) {}
    }
    return m;
  }

  // ---------- Oturumlar (yalnızca telefonda) ----------

  /// Öğrenciyi o günün o oturumuna yazar. Zaten varsa false döner.
  Future<bool> oturumEkle(OturumKaydi k) async =>
      await _db.insert('oturumlar', k.satir(), conflictAlgorithm: ConflictAlgorithm.ignore) != 0;

  /// O gün her oturumda kaç kişi var: {oturum: sayı}.
  /// Öğrencinin o gün o dersteki bütün oturum kayıtlarını siler (hoca yoklama listesinden
  /// silince). Silinen satır sayısını döner.
  Future<int> oturumKayitlariniSil(int dersId, String ogrenciNo, String gun) => _db.delete(
        'oturumlar',
        where: 'ders_id = ? AND ogrenci_no = ? AND gun = ?',
        whereArgs: [dersId, ogrenciNo, gun],
      );

  Future<Map<int, int>> oturumSayilari(int dersId, String gun) async {
    final r = await _db.rawQuery(
      'SELECT oturum, COUNT(*) AS n FROM oturumlar WHERE ders_id = ? AND gun = ? GROUP BY oturum',
      [dersId, gun],
    );
    return {for (final x in r) x['oturum'] as int: x['n'] as int};
  }

  /// O günün o oturumunda VAR yazılmış öğrenci numaraları.
  Future<Set<String>> oturumdakiler(int dersId, String gun, int oturum) async => (await _db.query(
        'oturumlar',
        columns: ['ogrenci_no'],
        where: 'ders_id = ? AND gun = ? AND oturum = ?',
        whereArgs: [dersId, gun, oturum],
      ))
          .map((r) => r['ogrenci_no'] as String)
          .toSet();

  /// Dersin bütün oturum kayıtları (Excel için).
  Future<List<OturumKaydi>> oturumKayitlari(int dersId) async =>
      (await _db.query('oturumlar', where: 'ders_id = ?', whereArgs: [dersId], orderBy: 'gun, oturum, ad_soyad'))
          .map(OturumKaydi.satirdan)
          .toList();

  Future<String?> metaOku(String k) async {
    final r = await _db.query('meta', where: 'anahtar = ?', whereArgs: [k]);
    return r.isEmpty ? null : r.first['deger'] as String?;
  }

  Future<void> metaYaz(String k, String? v) =>
      _db.insert('meta', {'anahtar': k, 'deger': v}, conflictAlgorithm: ConflictAlgorithm.replace);
}

/// Telefonda alınmış bir yoklama.
class YerelYoklama {
  YerelYoklama({
    String? id,
    required this.dersId,
    required this.dersKodu,
    required this.ogrenciNo,
    required this.adSoyad,
    required this.zaman,
    this.senkron = 0,
    this.hata,
  }) : id = id ?? uuidV4();

  final String id;
  final int dersId;
  final String dersKodu, ogrenciNo, adSoyad;
  final DateTime zaman;

  /// 0 bekliyor, 1 gönderildi, 2 sunucu reddetti.
  final int senkron;
  final String? hata;

  bool get bugun => isoTarih(zaman) == isoTarih(DateTime.now());

  Map<String, Object?> toRow() => {
        'id': id,
        'ders_id': dersId,
        'ders_kodu': dersKodu,
        'ogrenci_no': ogrenciNo,
        'ad_soyad': adSoyad,
        'zaman': zaman.toIso8601String(),
        'gun': isoTarih(zaman),
        'senkron': senkron,
        'hata': hata,
      };

  static YerelYoklama fromRow(Map<String, Object?> r) => YerelYoklama(
        id: r['id'] as String,
        dersId: r['ders_id'] as int,
        dersKodu: r['ders_kodu'] as String,
        ogrenciNo: r['ogrenci_no'] as String,
        adSoyad: r['ad_soyad'] as String,
        zaman: DateTime.parse(r['zaman'] as String),
        senkron: r['senkron'] as int,
        hata: r['hata'] as String?,
      );
}

final _rnd = Random.secure();

/// RFC 4122 v4 UUID (paket eklememek için elle).
String uuidV4() {
  final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Bir öğrencinin bir gün bir oturumda görülmesi (yalnızca telefonda).
class OturumKaydi {
  OturumKaydi({
    required this.dersId,
    required this.ogrenciNo,
    required this.adSoyad,
    required this.gun,
    required this.oturum,
    required this.zaman,
  });

  final int dersId;
  final String ogrenciNo, adSoyad;

  /// yyyy-MM-dd
  final String gun;

  /// 1, 2, 3
  final int oturum;
  final DateTime zaman;

  Map<String, Object?> satir() => {
        'ders_id': dersId,
        'ogrenci_no': ogrenciNo,
        'ad_soyad': adSoyad,
        'gun': gun,
        'oturum': oturum,
        'zaman': zaman.toIso8601String(),
      };

  static OturumKaydi satirdan(Map<String, Object?> r) => OturumKaydi(
        dersId: r['ders_id'] as int,
        ogrenciNo: r['ogrenci_no'] as String,
        adSoyad: r['ad_soyad'] as String,
        gun: r['gun'] as String,
        oturum: r['oturum'] as int,
        zaman: DateTime.tryParse(r['zaman'] as String? ?? '') ?? DateTime.now(),
      );
}
