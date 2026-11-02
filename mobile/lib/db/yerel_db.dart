import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/models.dart';

/// Telefondaki SQLite veritabanı (pomegranate.db).
///
/// Sunucunun (Postgres) küçük bir kopyası: dersler, öğrenciler (yüz vektörleriyle) ve
/// telefonda alınıp henüz sunucuya gitmemiş yoklamalar. Sync düğmesi önce sunucudan
/// ders/öğrenci çeker (pull), sonra bekleyen yoklamaları gönderir (push).
class YerelDb {
  YerelDb._(this._db);
  final Database _db;

  static const surum = 1;

  /// [factory] ve [yol] testler için (sqflite_common_ffi + inMemoryDatabasePath).
  static Future<YerelDb> ac({DatabaseFactory? factory, String? yol}) async {
    final f = factory ?? databaseFactory;
    final dosya = yol ?? p.join(await f.getDatabasesPath(), 'pomegranate.db');
    final db = await f.openDatabase(
      dosya,
      options: OpenDatabaseOptions(version: surum, onCreate: _olustur),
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
    await b.commit(noResult: true);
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
