import 'dart:convert';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/models.dart';

/// Telefondaki SQLite veritabanı. Her hoca için ayrı dosya: `pomegranate_h<hocaId>.db`.
///
/// Şema (v6) sunucudaki Postgres'in aynısıdır: aynı tablolar, aynı kolon adları, aynı kısıtlar
/// (unique'ler, CHECK'ler, "derste tek açık oturum" index'i, ON DELETE CASCADE).
/// Postgres'ten tek fark: alt tabloların FK'lerinde ON UPDATE CASCADE da var. Telefonda oluşturulan
/// satır önce negatif bir geçici id alır; senkronda sunucunun verdiği id ile değiştirilince bağlı
/// satırlar da kendiliğinden güncellenir.
///
/// Yalnızca telefonda olan tablolar:
/// * `bekleyen_islemler` — sunucuya gönderilmeyi bekleyen işlemler (sırasıyla gönderilir).
/// * `id_esleme` — geçici (negatif) id → sunucu id'si.
/// * `ogrenilen_vektorler`, `meta`, `eski_oturumlar` (v5'ten kalan oturum arşivi, yalnızca Excel için).
class YerelDb {
  YerelDb._(this._db);
  final Database _db;

  static const surum = 6;

  /// Ekranda ve sunucuda kullanılan oturum başlıkları (1, 2, 3).
  static const oturumBasliklari = ['Başta', 'Ortada', 'Sonda'];

  /// [factory] ve [yol] testler için (sqflite_common_ffi + inMemoryDatabasePath).
  static Future<YerelDb> ac({DatabaseFactory? factory, String? yol, String dosyaAdi = 'pomegranate.db'}) async {
    final f = factory ?? databaseFactory;
    final dosya = yol ?? p.join(await f.getDatabasesPath(), dosyaAdi);
    final db = await f.openDatabase(
      dosya,
      options: OpenDatabaseOptions(
        version: surum,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          final b = db.batch();
          _v6Sema(b);
          await b.commit(noResult: true);
        },
        onUpgrade: _yukselt,
      ),
    );
    return YerelDb._(db);
  }

  /// Testlerde ve hata ayıklamada doğrudan sorgu için.
  Database get ham => _db;

  Future<void> kapat() => _db.close();

  // =====================================================================================
  //  ŞEMA
  // =====================================================================================

  static void _v6Sema(Batch b) {
    b.execute('''
      CREATE TABLE hocalar (
        hoca_id           INTEGER PRIMARY KEY,
        ad_soyad          TEXT NOT NULL,
        kullanici_adi     TEXT NOT NULL,
        email             TEXT,
        rol               TEXT NOT NULL DEFAULT 'HOCA',
        aktif             INTEGER NOT NULL DEFAULT 1,
        olusturma_zamani  TEXT,
        guncelleme_zamani TEXT,
        son_giris_zamani  TEXT,
        CONSTRAINT chk_hoca_rol CHECK (rol IN ('HOCA', 'ADMIN'))
      )''');
    b.execute('CREATE UNIQUE INDEX uk_hocalar_kullanici_adi ON hocalar (lower(kullanici_adi))');
    b.execute('''
      CREATE TABLE dersler (
        ders_id   INTEGER PRIMARY KEY,
        ders_kodu TEXT NOT NULL,
        ders_adi  TEXT NOT NULL,
        hoca_id   INTEGER,
        CONSTRAINT uk_dersler_ders_kodu UNIQUE (ders_kodu),
        CONSTRAINT fk_ders_hoca FOREIGN KEY (hoca_id) REFERENCES hocalar (hoca_id)
          ON DELETE RESTRICT ON UPDATE CASCADE
      )''');
    b.execute('CREATE INDEX idx_dersler_hoca ON dersler (hoca_id)');
    b.execute('''
      CREATE TABLE ogrenciler (
        ogrenci_id       INTEGER PRIMARY KEY,
        ogrenci_no       TEXT NOT NULL,
        ogrenci_ad_soyad TEXT NOT NULL,
        ogrenci_yuz_veri TEXT,
        CONSTRAINT uk_ogrenciler_ogrenci_no UNIQUE (ogrenci_no)
      )''');
    b.execute('''
      CREATE TABLE ders_ogrenci (
        kayit_id     INTEGER PRIMARY KEY,
        ders_id      INTEGER NOT NULL,
        ogrenci_id   INTEGER NOT NULL,
        kayit_tarihi TEXT NOT NULL,
        CONSTRAINT uk_ders_ogrenci UNIQUE (ders_id, ogrenci_id),
        CONSTRAINT fk_ders_ogrenci_ders FOREIGN KEY (ders_id) REFERENCES dersler (ders_id)
          ON DELETE CASCADE ON UPDATE CASCADE,
        CONSTRAINT fk_ders_ogrenci_ogrenci FOREIGN KEY (ogrenci_id) REFERENCES ogrenciler (ogrenci_id)
          ON DELETE CASCADE ON UPDATE CASCADE
      )''');
    b.execute('''
      CREATE TABLE yoklama_oturumlari (
        oturum_id        INTEGER PRIMARY KEY,
        ders_id          INTEGER NOT NULL,
        tarih            TEXT NOT NULL,
        baslik           TEXT,
        aciklama         TEXT,
        durum            TEXT NOT NULL DEFAULT 'OPEN',
        olusturma_zamani TEXT NOT NULL,
        kapanis_zamani   TEXT,
        CONSTRAINT chk_oturum_durum CHECK (durum IN ('OPEN', 'CLOSED')),
        CONSTRAINT fk_oturum_ders FOREIGN KEY (ders_id) REFERENCES dersler (ders_id)
          ON DELETE CASCADE ON UPDATE CASCADE
      )''');
    b.execute("CREATE UNIQUE INDEX uk_ders_tek_acik_oturum ON yoklama_oturumlari (ders_id) WHERE durum = 'OPEN'");
    b.execute('CREATE INDEX idx_oturum_ders_tarih ON yoklama_oturumlari (ders_id, tarih)');
    b.execute('''
      CREATE TABLE yoklama (
        yoklama_id   INTEGER PRIMARY KEY,
        oturum_id    INTEGER NOT NULL,
        ders_id      INTEGER NOT NULL,
        ogrenci_id   INTEGER NOT NULL,
        tarih        TEXT NOT NULL,
        kayit_zamani TEXT NOT NULL,
        kaynak       TEXT NOT NULL DEFAULT 'CANLI',
        CONSTRAINT uk_oturum_ogrenci UNIQUE (oturum_id, ogrenci_id),
        CONSTRAINT fk_yoklama_oturum FOREIGN KEY (oturum_id) REFERENCES yoklama_oturumlari (oturum_id)
          ON DELETE CASCADE ON UPDATE CASCADE,
        CONSTRAINT fk_yoklama_ders FOREIGN KEY (ders_id) REFERENCES dersler (ders_id)
          ON DELETE CASCADE ON UPDATE CASCADE,
        CONSTRAINT fk_yoklama_ogrenci FOREIGN KEY (ogrenci_id) REFERENCES ogrenciler (ogrenci_id)
          ON DELETE CASCADE ON UPDATE CASCADE
      )''');
    b.execute('CREATE INDEX idx_yoklama_ders_tarih ON yoklama (ders_id, tarih)');
    b.execute('CREATE INDEX idx_yoklama_ogrenci ON yoklama (ogrenci_id)');

    // ---- yalnızca telefonda ----
    // durum: 0 bekliyor, 2 sunucu reddetti (tekrar denenmez, Ayarlar'da görünür).
    // ders_id / ogrenci_no / hedef_id: sorgu ve sıralama için (asıl veri `veri` JSON'unda).
    b.execute('''
      CREATE TABLE bekleyen_islemler (
        islem_id   INTEGER PRIMARY KEY AUTOINCREMENT,
        tur        TEXT NOT NULL,
        veri       TEXT NOT NULL,
        ders_id    INTEGER,
        ogrenci_no TEXT,
        hedef_id   INTEGER,
        durum      INTEGER NOT NULL DEFAULT 0,
        hata       TEXT,
        zaman      TEXT NOT NULL
      )''');
    b.execute('CREATE INDEX idx_islem_durum ON bekleyen_islemler (durum, islem_id)');
    b.execute('''
      CREATE TABLE id_esleme (
        tablo     TEXT NOT NULL,
        yerel_id  INTEGER NOT NULL,
        sunucu_id INTEGER NOT NULL,
        PRIMARY KEY (tablo, yerel_id)
      )''');
    b.execute('''
      CREATE TABLE IF NOT EXISTS ogrenilen_vektorler (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        ogrenci_no TEXT NOT NULL,
        vektor     TEXT NOT NULL,
        zaman      TEXT NOT NULL
      )''');
    b.execute('CREATE INDEX IF NOT EXISTS ogrenilen_ogrenci ON ogrenilen_vektorler (ogrenci_no)');
    b.execute('CREATE TABLE IF NOT EXISTS meta (anahtar TEXT PRIMARY KEY, deger TEXT)');
    b.execute('''
      CREATE TABLE IF NOT EXISTS eski_oturumlar (
        ders_id    INTEGER NOT NULL,
        ogrenci_no TEXT NOT NULL,
        ad_soyad   TEXT NOT NULL,
        gun        TEXT NOT NULL,
        oturum     INTEGER NOT NULL,
        zaman      TEXT NOT NULL,
        PRIMARY KEY (ders_id, ogrenci_no, gun, oturum)
      )''');
  }

  // ---------- Eski sürümlerden yükseltme ----------

  static Future<void> _yukselt(Database db, int eski, int yeni) async {
    final b = db.batch();
    // v1–v5 tabloları (yalnızca v6'ya taşımak için).
    if (eski < 2) _v2Gecmis(b);
    if (eski < 3) b.execute('CREATE TABLE ders_ogrenci (ders_id INTEGER NOT NULL, ogrenci_no TEXT NOT NULL, PRIMARY KEY (ders_id, ogrenci_no))');
    if (eski < 4) {
      b.execute('''
        CREATE TABLE oturumlar (ders_id INTEGER NOT NULL, ogrenci_no TEXT NOT NULL, ad_soyad TEXT NOT NULL,
          gun TEXT NOT NULL, oturum INTEGER NOT NULL, zaman TEXT NOT NULL, PRIMARY KEY (ders_id, ogrenci_no, gun, oturum))''');
    }
    if (eski < 5) {
      b.execute('''
        CREATE TABLE ogrenilen_vektorler (id INTEGER PRIMARY KEY AUTOINCREMENT, ogrenci_no TEXT NOT NULL,
          vektor TEXT NOT NULL, zaman TEXT NOT NULL)''');
    }
    await b.commit(noResult: true);
    if (eski < 6) await _v5tenV6ya(db);
  }

  static void _v2Gecmis(Batch b) {
    b.execute('''
      CREATE TABLE gecmis (yoklama_id INTEGER PRIMARY KEY, ders_id INTEGER NOT NULL, ders_kodu TEXT NOT NULL,
        ders_adi TEXT NOT NULL, ogrenci_id INTEGER NOT NULL, ogrenci_no TEXT NOT NULL, ad_soyad TEXT NOT NULL,
        tarih TEXT NOT NULL)''');
  }

  /// v5 → v6. Sunucudan gelen kopyalar (dersler, öğrenciler, ders-öğrenci) yeni tablolara taşınır.
  /// Sunucuya gitmemiş yoklamalar kaybolmaz: (ders, gün) başına bir oturum + bekleyen işlem olur
  /// (eski sürüm de günde bir oturum gönderiyordu). Sunucudaki geçmişin kopyası (`gecmis`) oturum
  /// bilgisi taşımadığı için taşınmaz; ilk senkronda yeniden çekilir. Başta/ortada/sonda kayıtları
  /// `eski_oturumlar` arşivine geçer (Excel'de görünmeye devam eder, sunucuya gönderilmez).
  static Future<void> _v5tenV6ya(Database db) async {
    for (final t in ['dersler', 'ogrenciler', 'ders_ogrenci', 'gecmis', 'yoklamalar', 'oturumlar']) {
      if (await _tabloVar(db, t)) await db.execute('ALTER TABLE $t RENAME TO v5_$t');
    }
    final b = db.batch();
    _v6Sema(b);
    await b.commit(noResult: true);

    if (await _tabloVar(db, 'v5_dersler')) {
      await db.execute('INSERT OR IGNORE INTO dersler (ders_id, ders_kodu, ders_adi) SELECT ders_id, ders_kodu, ders_adi FROM v5_dersler');
    }
    if (await _tabloVar(db, 'v5_ogrenciler')) {
      await db.execute('''
        INSERT OR IGNORE INTO ogrenciler (ogrenci_id, ogrenci_no, ogrenci_ad_soyad, ogrenci_yuz_veri)
        SELECT ogrenci_id, ogrenci_no, ad_soyad, yuz_veri FROM v5_ogrenciler''');
    }
    final bugun = isoTarih(DateTime.now());
    if (await _tabloVar(db, 'v5_ders_ogrenci')) {
      await db.execute('''
        INSERT OR IGNORE INTO ders_ogrenci (ders_id, ogrenci_id, kayit_tarihi)
        SELECT x.ders_id, o.ogrenci_id, ? FROM v5_ders_ogrenci x
          JOIN ogrenciler o ON o.ogrenci_no = x.ogrenci_no
          JOIN dersler d ON d.ders_id = x.ders_id''', [bugun]);
      // Telefonda üretilen kayıt id'leri negatif olsun: sunucudan gelen kayit_id'lerle çakışmasın.
      await db.execute('UPDATE ders_ogrenci SET kayit_id = -kayit_id - 1000000000 WHERE kayit_id > 0');
    }
    if (await _tabloVar(db, 'v5_oturumlar')) {
      await db.execute('INSERT OR IGNORE INTO eski_oturumlar SELECT * FROM v5_oturumlar');
    }

    if (await _tabloVar(db, 'v5_yoklamalar')) {
      final kalan = await db.query('v5_yoklamalar', where: 'senkron IN (0, 2)', orderBy: 'zaman');
      final yerel = _YerelIdUretici(db);
      final gunOturum = <String, int>{};
      for (final r in kalan) {
        final dersId = r['ders_id'] as int;
        final no = r['ogrenci_no'] as String;
        final ad = r['ad_soyad'] as String;
        final dersKodu = r['ders_kodu'] as String;
        final zaman = DateTime.parse(r['zaman'] as String);
        final gun = r['gun'] as String;
        final veri = {
          'dersId': dersId,
          'dersKodu': dersKodu,
          'ogrenciNo': no,
          'adSoyad': ad,
          'zaman': zaman.toIso8601String(),
        };
        final senkron = r['senkron'] as int;
        final ogr = await db.query('ogrenciler', columns: ['ogrenci_id'], where: 'ogrenci_no = ?', whereArgs: [no]);
        final dersVar = (await db.query('dersler', columns: ['ders_id'], where: 'ders_id = ?', whereArgs: [dersId])).isNotEmpty;
        if (senkron == 2 || ogr.isEmpty || !dersVar) {
          // Sunucunun reddettiği (ya da artık telefonda karşılığı olmayan) kayıt: yalnızca görünür kalır.
          await db.insert('bekleyen_islemler', {
            'tur': 'yoklama',
            'veri': jsonEncode(veri),
            'ders_id': dersId,
            'ogrenci_no': no,
            'durum': 2,
            'hata': (r['hata'] as String?) ?? 'Öğrenci ya da ders telefonda yok',
            'zaman': zaman.toIso8601String(),
          });
          continue;
        }
        final anahtar = '$dersId|$gun';
        var oturumId = gunOturum[anahtar];
        if (oturumId == null) {
          oturumId = await yerel.sonraki();
          gunOturum[anahtar] = oturumId;
          final isaret = 'mobil:${uuidV4()}';
          await db.insert('yoklama_oturumlari', {
            'oturum_id': oturumId,
            'ders_id': dersId,
            'tarih': gun,
            'baslik': 'Gezici yoklama (telefon)',
            'aciklama': isaret,
            'durum': 'CLOSED',
            'olusturma_zamani': zaman.toIso8601String(),
            'kapanis_zamani': zaman.toIso8601String(),
          });
          await _islemYaz(db, 'oturum_ac',
              {'oturumId': oturumId, 'dersId': dersId, 'tarih': gun, 'baslik': 'Gezici yoklama (telefon)', 'aciklama': isaret},
              dersId: dersId, hedefId: oturumId, zaman: zaman);
        }
        final yoklamaId = await yerel.sonraki();
        await db.insert('yoklama', {
          'yoklama_id': yoklamaId,
          'oturum_id': oturumId,
          'ders_id': dersId,
          'ogrenci_id': ogr.first['ogrenci_id'],
          'tarih': gun,
          'kayit_zamani': isoZamanOfsetli(zaman),
          'kaynak': 'CANLI',
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        await _islemYaz(db, 'yoklama', {...veri, 'yoklamaId': yoklamaId, 'oturumId': oturumId},
            dersId: dersId, ogrenciNo: no, hedefId: yoklamaId, zaman: zaman);
      }
      // Açılan geçmiş oturumlar sunucuda da kapatılsın.
      for (final e in gunOturum.entries) {
        await _islemYaz(db, 'oturum_kapat', {'oturumId': e.value, 'dersId': int.parse(e.key.split('|').first)},
            dersId: int.parse(e.key.split('|').first), hedefId: e.value);
      }
    }

    // Eski meta anahtarları (oturum_bitti:...) aynı anlamla kalır; son çekim zamanı sıfırlanır ki
    // ilk açılışta tam senkron istensin (geçmiş yeniden çekilecek).
    await db.delete('meta', where: 'anahtar = ?', whereArgs: ['son_cekim']);
    for (final t in ['dersler', 'ogrenciler', 'ders_ogrenci', 'gecmis', 'yoklamalar', 'oturumlar']) {
      await db.execute('DROP TABLE IF EXISTS v5_$t');
    }
  }

  static Future<bool> _tabloVar(DatabaseExecutor db, String ad) async =>
      (await db.rawQuery("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", [ad])).isNotEmpty;

  // =====================================================================================
  //  YARDIMCILAR
  // =====================================================================================

  /// Telefonda oluşturulan satırlar için yeni geçici (negatif) id. Bütün tablolarda ortak sayaç:
  /// silinen bir satırın id'si bir daha verilmez.
  Future<int> yeniYerelId([DatabaseExecutor? t]) => _YerelIdUretici(t ?? _db).sonraki();

  static Future<int> _islemYaz(DatabaseExecutor t, String tur, Map<String, Object?> veri,
      {int? dersId, String? ogrenciNo, int? hedefId, DateTime? zaman}) {
    return t.insert('bekleyen_islemler', {
      'tur': tur,
      'veri': jsonEncode(veri),
      'ders_id': dersId,
      'ogrenci_no': ogrenciNo,
      'hedef_id': hedefId,
      'durum': 0,
      'zaman': (zaman ?? DateTime.now()).toIso8601String(),
    });
  }

  /// Satır varsa günceller, yoksa ekler (eski Android SQLite'ında UPSERT yok; REPLACE ise satırı
  /// silip CASCADE ile bağlı kayıtları da götürür).
  static Future<void> _yazVeyaGuncelle(DatabaseExecutor t, String tablo, String pk, Map<String, Object?> satir) async {
    final n = await t.update(tablo, satir, where: '$pk = ?', whereArgs: [satir[pk]]);
    if (n == 0) await t.insert(tablo, satir);
  }

  // =====================================================================================
  //  HOCALAR
  // =====================================================================================

  Future<void> hocaYaz(Hoca h) => _yazVeyaGuncelle(_db, 'hocalar', 'hoca_id', h.satir());

  Future<Hoca?> hoca(int hocaId) async {
    final r = await _db.query('hocalar', where: 'hoca_id = ?', whereArgs: [hocaId]);
    return r.isEmpty ? null : Hoca.satirdan(r.first);
  }

  // =====================================================================================
  //  OKUMA (ekranlar)
  // =====================================================================================

  Future<List<Ders>> dersler() async => (await _db.query('dersler', orderBy: 'ders_kodu')).map(_ders).toList();

  Future<Ders?> ders(int dersId) async {
    final r = await _db.query('dersler', where: 'ders_id = ?', whereArgs: [dersId]);
    return r.isEmpty ? null : _ders(r.first);
  }

  static Ders _ders(Map<String, Object?> r) => Ders(
        dersId: r['ders_id'] as int,
        dersKodu: r['ders_kodu'] as String,
        dersAdi: r['ders_adi'] as String,
        hocaId: r['hoca_id'] as int?,
      );

  Future<List<Ogrenci>> ogrenciler() async =>
      (await _db.query('ogrenciler', orderBy: 'ogrenci_ad_soyad')).map(_ogrenci).toList();

  Future<Ogrenci?> ogrenci(String no) async {
    final r = await _db.query('ogrenciler', where: 'ogrenci_no = ?', whereArgs: [no]);
    return r.isEmpty ? null : _ogrenci(r.first);
  }

  static Ogrenci _ogrenci(Map<String, Object?> r) => Ogrenci(
        ogrenciId: r['ogrenci_id'] as int,
        ogrenciNo: r['ogrenci_no'] as String,
        adSoyad: r['ogrenci_ad_soyad'] as String,
        yuzVeri: r['ogrenci_yuz_veri'] as String?,
      );

  /// Derse kayıtlı öğrenciler.
  Future<List<Ogrenci>> dersOgrencileri(int dersId) async => (await _db.rawQuery('''
        SELECT o.* FROM ogrenciler o JOIN ders_ogrenci x ON x.ogrenci_id = o.ogrenci_id
         WHERE x.ders_id = ? ORDER BY o.ogrenci_ad_soyad''', [dersId]))
      .map(_ogrenci)
      .toList();

  /// Ekranların gösterdiği yoklama listesi: (ders, öğrenci, gün) başına bir satır. Öğrenci o gün
  /// birden fazla oturumda görüldüyse oturum başlıkları [YoklamaKaydi.oturumlar]'da.
  Future<List<YoklamaKaydi>> kayitlar({int? dersId, String? ogrenciNo, DateTime? gun}) async {
    final w = <String>[];
    final a = <Object?>[];
    if (dersId != null) {
      w.add('y.ders_id = ?');
      a.add(dersId);
    }
    if (ogrenciNo != null) {
      w.add('o.ogrenci_no = ?');
      a.add(ogrenciNo);
    }
    if (gun != null) {
      w.add('y.tarih = ?');
      a.add(isoTarih(gun));
    }
    final r = await _db.rawQuery('''
      SELECT y.ders_id, y.ogrenci_id, y.tarih, o.ogrenci_no, o.ogrenci_ad_soyad, d.ders_kodu, d.ders_adi,
             MIN(y.yoklama_id) AS ilk_id, MIN(y.kayit_zamani) AS ilk_zaman,
             GROUP_CONCAT(COALESCE(t.baslik, ''), '|') AS basliklar,
             MAX(CASE WHEN p.islem_id IS NULL THEN 0 ELSE 1 END) AS bekliyor
        FROM yoklama y
        JOIN ogrenciler o ON o.ogrenci_id = y.ogrenci_id
        JOIN dersler d ON d.ders_id = y.ders_id
        LEFT JOIN yoklama_oturumlari t ON t.oturum_id = y.oturum_id
        LEFT JOIN bekleyen_islemler p ON p.tur = 'yoklama' AND p.durum = 0 AND p.hedef_id = y.yoklama_id
       ${w.isEmpty ? '' : 'WHERE ${w.join(' AND ')}'}
       GROUP BY y.ders_id, y.ogrenci_id, y.tarih
       ORDER BY y.tarih DESC, o.ogrenci_ad_soyad
    ''', a);
    return r
        .map((m) => YoklamaKaydi(
              yoklamaId: m['ilk_id'] as int,
              ogrenciId: m['ogrenci_id'] as int,
              ogrenciNo: m['ogrenci_no'] as String,
              adSoyad: m['ogrenci_ad_soyad'] as String,
              dersId: m['ders_id'] as int,
              dersKodu: m['ders_kodu'] as String,
              dersAdi: m['ders_adi'] as String,
              tarih: DateTime.parse(m['tarih'] as String),
              kayitZamani: DateTime.tryParse((m['ilk_zaman'] as String?) ?? ''),
              oturumlar: ((m['basliklar'] as String?) ?? '').split('|').where((s) => s.isNotEmpty).toSet().toList(),
              bekliyor: (m['bekliyor'] as int) == 1,
            ))
        .toList();
  }

  // =====================================================================================
  //  YEREL DEĞİŞİKLİKLER (internetsiz; her biri bir bekleyen işlem bırakır)
  // =====================================================================================

  /// Telefonda ders oluşturur. Aynı kod (büyük/küçük harf duyarsız) varsa [CakismaHatasi].
  Future<Ders> dersEkle(String kod, String ad, {int? hocaId}) => _db.transaction((t) async {
        final var_ = await t.rawQuery('SELECT 1 FROM dersler WHERE lower(ders_kodu) = lower(?)', [kod]);
        if (var_.isNotEmpty) throw CakismaHatasi('Bu ders koduna ait bir ders zaten var: $kod');
        final id = await yeniYerelId(t);
        await t.insert('dersler', {'ders_id': id, 'ders_kodu': kod, 'ders_adi': ad, 'hoca_id': hocaId});
        await _islemYaz(t, 'ders_ekle', {'dersId': id, 'dersKodu': kod, 'dersAdi': ad}, dersId: id, hedefId: id);
        return Ders(dersId: id, dersKodu: kod, dersAdi: ad, hocaId: hocaId);
      });

  /// Dersi ve ona bağlı her şeyi telefondan siler; o derse ait bekleyen işlemler de gider.
  /// (Sunucudaki ders için önce sunucudan silinmiş olmalı.)
  Future<void> dersSil(int dersId) => _db.transaction((t) async {
        await t.delete('bekleyen_islemler', where: 'ders_id = ?', whereArgs: [dersId]);
        await t.delete('dersler', where: 'ders_id = ?', whereArgs: [dersId]);
      });

  /// Telefonda öğrenci kaydeder. Numara varsa [CakismaHatasi].
  Future<Ogrenci> ogrenciEkle(String no, String adSoyad, String? yuzVeri) => _db.transaction((t) async {
        final var_ = await t.query('ogrenciler', columns: ['ogrenci_id'], where: 'ogrenci_no = ?', whereArgs: [no]);
        if (var_.isNotEmpty) throw CakismaHatasi('Bu numaraya ait bir öğrenci zaten var: $no');
        final id = await yeniYerelId(t);
        await t.insert('ogrenciler', {'ogrenci_id': id, 'ogrenci_no': no, 'ogrenci_ad_soyad': adSoyad, 'ogrenci_yuz_veri': yuzVeri});
        await _islemYaz(t, 'ogrenci_kayit', {'ogrenciId': id, 'ogrenciNo': no, 'adSoyad': adSoyad, 'yuzVeri': yuzVeri},
            ogrenciNo: no, hedefId: id);
        return Ogrenci(ogrenciId: id, ogrenciNo: no, adSoyad: adSoyad, yuzVeri: yuzVeri);
      });

  /// Öğrencinin adını ve/veya yüz verisini telefonda değiştirir. Öğrenci henüz sunucuya
  /// gönderilmediyse kayıt işlemi güncellenir; yoksa ayrı bir güncelleme işlemi bırakılır.
  Future<Ogrenci?> ogrenciGuncelle(String no, {String? adSoyad, String? yuzVeri}) => _db.transaction((t) async {
        final r = await t.query('ogrenciler', where: 'ogrenci_no = ?', whereArgs: [no]);
        if (r.isEmpty) return null;
        final degisen = <String, Object?>{
          if (adSoyad != null) 'ogrenci_ad_soyad': adSoyad,
          if (yuzVeri != null) 'ogrenci_yuz_veri': yuzVeri,
        };
        if (degisen.isEmpty) return _ogrenci(r.first);
        await t.update('ogrenciler', degisen, where: 'ogrenci_no = ?', whereArgs: [no]);
        final kayit = await t.query('bekleyen_islemler',
            where: "tur = 'ogrenci_kayit' AND durum = 0 AND ogrenci_no = ?", whereArgs: [no]);
        if (kayit.isNotEmpty) {
          final v = jsonDecode(kayit.first['veri'] as String) as Map<String, dynamic>;
          if (adSoyad != null) v['adSoyad'] = adSoyad;
          if (yuzVeri != null) v['yuzVeri'] = yuzVeri;
          await t.update('bekleyen_islemler', {'veri': jsonEncode(v)},
              where: 'islem_id = ?', whereArgs: [kayit.first['islem_id']]);
        } else {
          await _islemYaz(t, 'ogrenci_guncelle', {'ogrenciNo': no, 'adSoyad': adSoyad, 'yuzVeri': yuzVeri}, ogrenciNo: no);
        }
        return _ogrenci((await t.query('ogrenciler', where: 'ogrenci_no = ?', whereArgs: [no])).first);
      });

  /// Öğrenciyi telefondan siler (bekleyen işlemleri de). Sunucudaki öğrenci için önce sunucudan silinmiş olmalı.
  Future<void> ogrenciSil(String no) => _db.transaction((t) async {
        await t.delete('bekleyen_islemler', where: 'ogrenci_no = ?', whereArgs: [no]);
        await t.delete('ogrenciler', where: 'ogrenci_no = ?', whereArgs: [no]);
        await t.delete('ogrenilen_vektorler', where: 'ogrenci_no = ?', whereArgs: [no]);
      });

  /// Öğrenciyi derse ekler. Zaten kayıtlıysa false.
  Future<bool> dersOgrenciEkle(int dersId, String no) => _db.transaction((t) async {
        final o = await t.query('ogrenciler', columns: ['ogrenci_id'], where: 'ogrenci_no = ?', whereArgs: [no]);
        if (o.isEmpty) throw CakismaHatasi('Öğrenci telefonda yok: $no');
        final n = await t.insert(
          'ders_ogrenci',
          {
            'kayit_id': await yeniYerelId(t),
            'ders_id': dersId,
            'ogrenci_id': o.first['ogrenci_id'],
            'kayit_tarihi': isoTarih(DateTime.now()),
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (n == 0) return false;
        // Aynı öğrenci için gönderilmemiş bir "çıkar" varsa ikisi birbirini götürür.
        final iptal = await t.delete('bekleyen_islemler',
            where: "tur = 'ders_ogrenci_cikar' AND durum = 0 AND ders_id = ? AND ogrenci_no = ?", whereArgs: [dersId, no]);
        if (iptal == 0) {
          await _islemYaz(t, 'ders_ogrenci_ekle', {'dersId': dersId, 'ogrenciNo': no}, dersId: dersId, ogrenciNo: no);
        }
        return true;
      });

  Future<void> dersOgrenciSil(int dersId, String no) => _db.transaction((t) async {
        final n = await t.rawDelete('''
          DELETE FROM ders_ogrenci WHERE ders_id = ?
             AND ogrenci_id = (SELECT ogrenci_id FROM ogrenciler WHERE ogrenci_no = ?)''', [dersId, no]);
        if (n == 0) return;
        final iptal = await t.delete('bekleyen_islemler',
            where: "tur = 'ders_ogrenci_ekle' AND durum = 0 AND ders_id = ? AND ogrenci_no = ?", whereArgs: [dersId, no]);
        if (iptal == 0) {
          await _islemYaz(t, 'ders_ogrenci_cikar', {'dersId': dersId, 'ogrenciNo': no}, dersId: dersId, ogrenciNo: no);
        }
      });

  // ---------- Oturumlar ----------

  /// [n]. oturumun başlığı (1 → "Başta").
  static String oturumBasligi(int n) => oturumBasliklari[(n - 1).clamp(0, oturumBasliklari.length - 1)];

  /// Başlıktan oturum numarası (bilinmeyen başlık → null).
  static int? oturumNumarasi(String? baslik) {
    final i = oturumBasliklari.indexOf(baslik ?? '');
    return i < 0 ? null : i + 1;
  }

  /// Öğrenciyi bugünün [n]. oturumuna VAR yazar. Oturum yoksa açılır; kapalıysa yeniden açılır.
  /// Derste başka bir açık oturum varsa (ör. dünden kalan) önce o kapatılır: sunucudaki gibi bir
  /// derste aynı anda tek açık oturum olur. Öğrenci bu oturumda zaten varsa false.
  Future<bool> oturumaYaz(Ders ders, Ogrenci o, int n, {DateTime? zaman}) => _db.transaction((t) async {
        final z = zaman ?? DateTime.now();
        final oturumId = await _oturumuAc(t, ders.dersId, isoTarih(z), oturumBasligi(n), z);
        final yid = await yeniYerelId(t);
        final eklendi = await t.insert(
          'yoklama',
          {
            'yoklama_id': yid,
            'oturum_id': oturumId,
            'ders_id': ders.dersId,
            'ogrenci_id': o.ogrenciId,
            'tarih': isoTarih(z),
            'kayit_zamani': isoZamanOfsetli(z),
            'kaynak': 'CANLI',
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        if (eklendi == 0) return false;
        await _islemYaz(
            t,
            'yoklama',
            {
              'yoklamaId': yid,
              'oturumId': oturumId,
              'dersId': ders.dersId,
              'dersKodu': ders.dersKodu,
              'ogrenciNo': o.ogrenciNo,
              'adSoyad': o.adSoyad,
              'zaman': z.toIso8601String(),
            },
            dersId: ders.dersId,
            ogrenciNo: o.ogrenciNo,
            hedefId: yid,
            zaman: z);
        return true;
      });

  /// (ders, gün, başlık) oturumunu açık hale getirir ve id'sini döner.
  Future<int> _oturumuAc(Transaction t, int dersId, String gun, String baslik, DateTime z) async {
    final mevcut = await t.query('yoklama_oturumlari',
        where: 'ders_id = ? AND tarih = ? AND baslik = ?',
        whereArgs: [dersId, gun, baslik],
        orderBy: "CASE durum WHEN 'OPEN' THEN 0 ELSE 1 END, olusturma_zamani DESC",
        limit: 1);
    if (mevcut.isNotEmpty && mevcut.first['durum'] == 'OPEN') return mevcut.first['oturum_id'] as int;

    // Derste başka açık oturum varsa kapat.
    final acik = await t.query('yoklama_oturumlari', columns: ['oturum_id'], where: "ders_id = ? AND durum = 'OPEN'", whereArgs: [dersId]);
    for (final a in acik) {
      await _oturumKapat(t, a['oturum_id'] as int, dersId, z);
    }

    if (mevcut.isNotEmpty) {
      final id = mevcut.first['oturum_id'] as int;
      await t.update('yoklama_oturumlari', {'durum': 'OPEN', 'kapanis_zamani': null}, where: 'oturum_id = ?', whereArgs: [id]);
      // Gönderilmemiş bir "kapat" varsa onu geri al; yoksa sunucuda da yeniden açılsın.
      final iptal = await t.delete('bekleyen_islemler',
          where: "tur = 'oturum_kapat' AND durum = 0 AND hedef_id = ?", whereArgs: [id]);
      if (iptal == 0) {
        await _islemYaz(t, 'oturum_yeniden_ac', {'oturumId': id, 'dersId': dersId}, dersId: dersId, hedefId: id, zaman: z);
      }
      return id;
    }

    final id = await yeniYerelId(t);
    final isaret = 'mobil:${uuidV4()}';
    await t.insert('yoklama_oturumlari', {
      'oturum_id': id,
      'ders_id': dersId,
      'tarih': gun,
      'baslik': baslik,
      'aciklama': isaret,
      'durum': 'OPEN',
      'olusturma_zamani': isoZamanOfsetli(z),
    });
    await _islemYaz(t, 'oturum_ac', {'oturumId': id, 'dersId': dersId, 'tarih': gun, 'baslik': baslik, 'aciklama': isaret},
        dersId: dersId, hedefId: id, zaman: z);
    return id;
  }

  Future<void> _oturumKapat(DatabaseExecutor t, int oturumId, int dersId, DateTime z) async {
    final n = await t.update('yoklama_oturumlari', {'durum': 'CLOSED', 'kapanis_zamani': isoZamanOfsetli(z)},
        where: "oturum_id = ? AND durum = 'OPEN'", whereArgs: [oturumId]);
    if (n == 0) return;
    final iptal = await t.delete('bekleyen_islemler',
        where: "tur = 'oturum_yeniden_ac' AND durum = 0 AND hedef_id = ?", whereArgs: [oturumId]);
    if (iptal == 0) {
      await _islemYaz(t, 'oturum_kapat', {'oturumId': oturumId, 'dersId': dersId}, dersId: dersId, hedefId: oturumId, zaman: z);
    }
  }

  /// Bugünün [n]. oturumunu kapatır (açıksa).
  Future<void> oturumuKapat(int dersId, DateTime gun, int n) => _db.transaction((t) async {
        final r = await t.query('yoklama_oturumlari',
            columns: ['oturum_id'],
            where: "ders_id = ? AND tarih = ? AND baslik = ? AND durum = 'OPEN'",
            whereArgs: [dersId, isoTarih(gun), oturumBasligi(n)]);
        for (final x in r) {
          await _oturumKapat(t, x['oturum_id'] as int, dersId, DateTime.now());
        }
      });

  /// O gün her oturumda kaç kişi var: {oturum no: sayı}.
  Future<Map<int, int>> oturumSayilari(int dersId, String gun) async {
    final r = await _db.rawQuery('''
      SELECT t.baslik, COUNT(DISTINCT y.ogrenci_id) AS n FROM yoklama y
        JOIN yoklama_oturumlari t ON t.oturum_id = y.oturum_id
       WHERE t.ders_id = ? AND t.tarih = ? GROUP BY t.baslik''', [dersId, gun]);
    final m = <int, int>{};
    for (final x in r) {
      final no = oturumNumarasi(x['baslik'] as String?);
      if (no != null) m[no] = (m[no] ?? 0) + (x['n'] as int);
    }
    return m;
  }

  /// O günün [n]. oturumunda VAR yazılmış öğrenci numaraları.
  Future<Set<String>> oturumdakiler(int dersId, String gun, int n) async => (await _db.rawQuery('''
        SELECT o.ogrenci_no FROM yoklama y
          JOIN yoklama_oturumlari t ON t.oturum_id = y.oturum_id
          JOIN ogrenciler o ON o.ogrenci_id = y.ogrenci_id
         WHERE t.ders_id = ? AND t.tarih = ? AND t.baslik = ?''', [dersId, gun, oturumBasligi(n)]))
          .map((r) => r['ogrenci_no'] as String)
          .toSet();

  /// Dersin bütün başta/ortada/sonda kayıtları (Excel için): oturum tablosundakiler + v5 arşivi.
  Future<List<OturumKaydi>> oturumKayitlari(int dersId) async {
    final r = await _db.rawQuery('''
      SELECT t.ders_id, o.ogrenci_no, o.ogrenci_ad_soyad AS ad_soyad, t.tarih AS gun, t.baslik, y.kayit_zamani AS zaman
        FROM yoklama y
        JOIN yoklama_oturumlari t ON t.oturum_id = y.oturum_id
        JOIN ogrenciler o ON o.ogrenci_id = y.ogrenci_id
       WHERE t.ders_id = ? AND t.baslik IN (?, ?, ?)''', [dersId, ...oturumBasliklari]);
    final l = [
      for (final x in r)
        OturumKaydi(
          dersId: x['ders_id'] as int,
          ogrenciNo: x['ogrenci_no'] as String,
          adSoyad: x['ad_soyad'] as String,
          gun: x['gun'] as String,
          oturum: oturumNumarasi(x['baslik'] as String?)!,
          zaman: DateTime.tryParse(x['zaman'] as String? ?? '') ?? DateTime.now(),
        ),
    ];
    final yeni = {for (final k in l) '${k.ogrenciNo}|${k.gun}|${k.oturum}'};
    for (final x in await _db.query('eski_oturumlar', where: 'ders_id = ?', whereArgs: [dersId])) {
      final k = OturumKaydi.satirdan(x);
      if (!yeni.contains('${k.ogrenciNo}|${k.gun}|${k.oturum}')) l.add(k);
    }
    l.sort((a, b) {
      final c = a.gun.compareTo(b.gun);
      if (c != 0) return c;
      final d = a.oturum.compareTo(b.oturum);
      return d != 0 ? d : a.adSoyad.compareTo(b.adSoyad);
    });
    return l;
  }

  /// Bir öğrencinin o gün o dersteki bütün yoklamalarını (bütün oturumlarda) siler. Telefonda
  /// alınıp henüz gönderilmemiş olanlar yalnızca telefondan gider; sunucuya gitmiş olanlar için
  /// silme işlemi bırakılır (oturum + öğrenci no ile: sunucudaki yoklama id'si bilinmese de bulunur).
  /// Silinen satır sayısını döner.
  Future<int> yoklamalariSil(int dersId, String ogrenciNo, String gun) => _db.transaction((t) async {
        final r = await t.rawQuery('''
          SELECT y.yoklama_id, y.oturum_id, d.ders_kodu, o.ogrenci_ad_soyad FROM yoklama y
            JOIN ogrenciler o ON o.ogrenci_id = y.ogrenci_id
            JOIN dersler d ON d.ders_id = y.ders_id
           WHERE y.ders_id = ? AND o.ogrenci_no = ? AND y.tarih = ?''', [dersId, ogrenciNo, gun]);
        for (final x in r) {
          final id = x['yoklama_id'] as int;
          final gonderilmemis = await t.delete('bekleyen_islemler',
              where: "tur = 'yoklama' AND durum = 0 AND hedef_id = ?", whereArgs: [id]);
          if (gonderilmemis == 0) {
            await _islemYaz(
                t,
                'yoklama_sil',
                {
                  'yoklamaId': id,
                  'oturumId': x['oturum_id'],
                  'dersId': dersId,
                  'dersKodu': x['ders_kodu'],
                  'ogrenciNo': ogrenciNo,
                  'adSoyad': x['ogrenci_ad_soyad'],
                  'tarih': gun,
                },
                dersId: dersId,
                ogrenciNo: ogrenciNo,
                hedefId: id);
          }
          await t.delete('yoklama', where: 'yoklama_id = ?', whereArgs: [id]);
        }
        return r.length;
      });

  // =====================================================================================
  //  BEKLEYEN İŞLEMLER (senkron)
  // =====================================================================================

  Future<List<BekleyenIslem>> islemler({int durum = 0}) async =>
      (await _db.query('bekleyen_islemler', where: 'durum = ?', whereArgs: [durum], orderBy: 'islem_id'))
          .map(BekleyenIslem.satirdan)
          .toList();

  Future<int> islemSayisi({int durum = 0}) async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM bekleyen_islemler WHERE durum = ?', [durum])) ?? 0;

  Future<void> islemTamam(int islemId) => _db.delete('bekleyen_islemler', where: 'islem_id = ?', whereArgs: [islemId]);

  /// Sunucu işlemi reddetti: tekrar denenmez, Ayarlar'da görünür. Telefonda alınmış yoklama
  /// reddedildiyse satırı listelerden kalkar (bilgisi işlemde durur).
  Future<void> islemReddet(BekleyenIslem i, String mesaj) => _db.transaction((t) async {
        await t.update('bekleyen_islemler', {'durum': 2, 'hata': mesaj}, where: 'islem_id = ?', whereArgs: [i.islemId]);
        if (i.tur == 'yoklama' && i.hedefId != null && i.hedefId! < 0) {
          await t.delete('yoklama', where: 'yoklama_id = ?', whereArgs: [i.hedefId]);
        }
      });

  Future<void> reddedilenleriSil() => _db.delete('bekleyen_islemler', where: 'durum = 2');

  /// Geçici id'nin sunucudaki karşılığı (henüz yoksa null). Pozitif id olduğu gibi döner.
  Future<int?> sunucuId(String tablo, int id) async {
    if (id > 0) return id;
    final r = await _db.query('id_esleme', columns: ['sunucu_id'], where: 'tablo = ? AND yerel_id = ?', whereArgs: [tablo, id]);
    return r.isEmpty ? null : r.first['sunucu_id'] as int;
  }

  static Future<int?> _cozT(DatabaseExecutor t, String tablo, int? id) async {
    if (id == null || id > 0) return id;
    final r = await t.query('id_esleme', columns: ['sunucu_id'], where: 'tablo = ? AND yerel_id = ?', whereArgs: [tablo, id]);
    return r.isEmpty ? id : r.first['sunucu_id'] as int;
  }

  /// Telefonda oluşturulan satırın geçici id'sini sunucunun verdiği id ile değiştirir. Bağlı
  /// satırlar ON UPDATE CASCADE ile güncellenir. Sunucu id'si telefonda zaten varsa (ör. aynı
  /// ders bir çekimde gelmişse) iki satır birleştirilir.
  Future<void> idDegistir(String tablo, int yerel, int sunucu) => _db.transaction((t) => _idDegistir(t, tablo, yerel, sunucu));

  static const _pk = {'dersler': 'ders_id', 'ogrenciler': 'ogrenci_id', 'yoklama_oturumlari': 'oturum_id'};

  static Future<void> _idDegistir(Transaction t, String tablo, int yerel, int sunucu) async {
    final pk = _pk[tablo]!;
    await t.insert('id_esleme', {'tablo': tablo, 'yerel_id': yerel, 'sunucu_id': sunucu},
        conflictAlgorithm: ConflictAlgorithm.replace);
    final yerelVar = (await t.query(tablo, columns: [pk], where: '$pk = ?', whereArgs: [yerel])).isNotEmpty;
    if (!yerelVar) return;
    final sunucuVar = (await t.query(tablo, columns: [pk], where: '$pk = ?', whereArgs: [sunucu])).isNotEmpty;
    if (!sunucuVar) {
      await t.update(tablo, {pk: sunucu}, where: '$pk = ?', whereArgs: [yerel]);
    } else {
      // Birleştir: bağlı satırları sunucudakine taşı (çakışanlar atlanır), sonra yereli sil.
      switch (tablo) {
        case 'dersler':
          await t.rawUpdate('UPDATE OR IGNORE ders_ogrenci SET ders_id = ? WHERE ders_id = ?', [sunucu, yerel]);
          // Aynı derste iki açık oturum olmasın: yerelden gelen açık oturumu kapat.
          await t.rawUpdate("UPDATE yoklama_oturumlari SET durum = 'CLOSED' WHERE ders_id = ? AND durum = 'OPEN' "
              "AND EXISTS (SELECT 1 FROM yoklama_oturumlari x WHERE x.ders_id = ? AND x.durum = 'OPEN')", [yerel, sunucu]);
          await t.rawUpdate('UPDATE OR IGNORE yoklama_oturumlari SET ders_id = ? WHERE ders_id = ?', [sunucu, yerel]);
          await t.rawUpdate('UPDATE OR IGNORE yoklama SET ders_id = ? WHERE ders_id = ?', [sunucu, yerel]);
        case 'ogrenciler':
          await t.rawUpdate('UPDATE OR IGNORE ders_ogrenci SET ogrenci_id = ? WHERE ogrenci_id = ?', [sunucu, yerel]);
          await t.rawUpdate('UPDATE OR IGNORE yoklama SET ogrenci_id = ? WHERE ogrenci_id = ?', [sunucu, yerel]);
        case 'yoklama_oturumlari':
          await t.rawUpdate('UPDATE OR IGNORE yoklama SET oturum_id = ? WHERE oturum_id = ?', [sunucu, yerel]);
      }
      await t.delete(tablo, where: '$pk = ?', whereArgs: [yerel]);
    }
    if (tablo == 'dersler') {
      await t.update('bekleyen_islemler', {'ders_id': sunucu}, where: 'ders_id = ?', whereArgs: [yerel]);
    }
    await t.update('bekleyen_islemler', {'hedef_id': sunucu},
        where: "hedef_id = ? AND tur IN ('ders_ekle', 'ogrenci_kayit', 'oturum_ac', 'oturum_kapat', 'oturum_yeniden_ac')",
        whereArgs: [yerel]);
  }

  // =====================================================================================
  //  SUNUCUDAN ÇEKİM: sunucudaki durum + gönderilmemiş yerel değişiklikler
  // =====================================================================================

  /// Giriş yapan hoca ve derslerin sahipleri.
  Future<void> hocalariYaz(List<Hoca> l) => _db.transaction((t) async {
        for (final h in l) {
          await _yazVeyaGuncelle(t, 'hocalar', 'hoca_id', h.satir());
        }
      });

  /// Sunucudaki ders listesini yazar. Telefonda bekleyen (negatif id'li) dersler kalır. Aynı
  /// kodda sunucu dersi varsa yerel ders ona bağlanır (bekleyen "ders ekle" işlemi düşer).
  /// Sunucuda olmayan (silinmiş ya da başka hocaya geçmiş) dersler telefondan silinir.
  /// Bağlanan yerel derslerin kodlarını döner.
  Future<List<String>> dersleriYaz(List<Ders> l) => _db.transaction((t) async {
        final baglanan = <String>[];
        for (final d in l) {
          final ayniKod = await t.rawQuery(
              'SELECT ders_id FROM dersler WHERE lower(ders_kodu) = lower(?) AND ders_id <> ?', [d.dersKodu, d.dersId]);
          for (final x in ayniKod) {
            final eski = x['ders_id'] as int;
            if (eski < 0) {
              await t.delete('bekleyen_islemler', where: "tur = 'ders_ekle' AND hedef_id = ?", whereArgs: [eski]);
              await _idDegistir(t, 'dersler', eski, d.dersId);
              baglanan.add(d.dersKodu);
            } else {
              await t.delete('dersler', where: 'ders_id = ?', whereArgs: [eski]); // sunucuda silinip yeniden açılmış
            }
          }
          await _yazVeyaGuncelle(t, 'dersler', 'ders_id',
              {'ders_id': d.dersId, 'ders_kodu': d.dersKodu, 'ders_adi': d.dersAdi, 'hoca_id': d.hocaId});
        }
        final idler = l.map((d) => d.dersId).toList();
        await t.delete('dersler',
            where: 'ders_id > 0${idler.isEmpty ? '' : ' AND ders_id NOT IN (${List.filled(idler.length, '?').join(',')})'}',
            whereArgs: idler);
        return baglanan;
      });

  /// Sunucudaki öğrenci havuzunu yazar. Telefonda kaydedilmiş (negatif id'li) bir öğrencinin
  /// numarası sunucuda varsa sunucudaki esas alınır: yerel öğrenci ona bağlanır, yüz verisi
  /// sunucudaki kalır. Bağlanan numaraları döner.
  Future<List<String>> ogrencileriYaz(List<Ogrenci> l) => _db.transaction((t) async {
        final baglanan = <String>[];
        for (final o in l) {
          final ayniNo = await t.query('ogrenciler',
              columns: ['ogrenci_id'], where: 'ogrenci_no = ? AND ogrenci_id <> ?', whereArgs: [o.ogrenciNo, o.ogrenciId]);
          for (final x in ayniNo) {
            final eski = x['ogrenci_id'] as int;
            if (eski < 0) {
              await t.delete('bekleyen_islemler', where: "tur = 'ogrenci_kayit' AND hedef_id = ?", whereArgs: [eski]);
              await _idDegistir(t, 'ogrenciler', eski, o.ogrenciId);
              baglanan.add(o.ogrenciNo);
            } else {
              await t.delete('ogrenciler', where: 'ogrenci_id = ?', whereArgs: [eski]);
            }
          }
          await _yazVeyaGuncelle(t, 'ogrenciler', 'ogrenci_id', {
            'ogrenci_id': o.ogrenciId,
            'ogrenci_no': o.ogrenciNo,
            'ogrenci_ad_soyad': o.adSoyad,
            'ogrenci_yuz_veri': o.yuzVeri,
          });
        }
        final idler = l.map((o) => o.ogrenciId).toSet().toList();
        // Büyük listelerde IN (...) sınırına takılmamak için geçici tablo.
        await t.execute('CREATE TEMP TABLE IF NOT EXISTS _sunucu_ogrenci (id INTEGER PRIMARY KEY)');
        await t.delete('_sunucu_ogrenci');
        final b = t.batch();
        for (final id in idler) {
          b.insert('_sunucu_ogrenci', {'id': id});
        }
        await b.commit(noResult: true);
        await t.rawDelete('DELETE FROM ogrenciler WHERE ogrenci_id > 0 AND ogrenci_id NOT IN (SELECT id FROM _sunucu_ogrenci)');
        // Gönderilmemiş ad/yüz değişiklikleri üstte kalsın.
        for (final i in (await t.query('bekleyen_islemler', where: "tur = 'ogrenci_guncelle' AND durum = 0", orderBy: 'islem_id'))
            .map(BekleyenIslem.satirdan)) {
          await t.update(
              'ogrenciler',
              {
                if (i.veri['adSoyad'] != null) 'ogrenci_ad_soyad': i.veri['adSoyad'],
                if (i.veri['yuzVeri'] != null) 'ogrenci_yuz_veri': i.veri['yuzVeri'],
              },
              where: 'ogrenci_no = ?',
              whereArgs: [i.veri['ogrenciNo']]);
        }
        return baglanan;
      });

  /// Bir dersin sunucudaki kayıtlı öğrencilerini, oturumlarını ve yoklamalarını yazar.
  /// Gönderilmemiş yerel değişiklikler (ekleme/çıkarma, oturum aç/kapat, yoklama, silme) korunur.
  Future<void> dersVerisiniYaz(int dersId, List<KayitliOgrenci> kayitli, List<OturumBilgi> oturumlar, List<YoklamaKaydi> yoklamalar) =>
      _db.transaction((t) async {
        if ((await t.query('dersler', columns: ['ders_id'], where: 'ders_id = ?', whereArgs: [dersId])).isEmpty) return;
        final bekleyen = (await t.query('bekleyen_islemler', where: 'durum = 0 AND ders_id = ?', whereArgs: [dersId], orderBy: 'islem_id'))
            .map(BekleyenIslem.satirdan)
            .toList();

        // 1) Ders-öğrenci: sunucudaki liste + gönderilmemiş ekle/çıkar.
        await t.delete('ders_ogrenci', where: 'ders_id = ?', whereArgs: [dersId]);
        for (final k in kayitli) {
          await t.rawInsert('''
            INSERT OR IGNORE INTO ders_ogrenci (kayit_id, ders_id, ogrenci_id, kayit_tarihi)
            SELECT ?, ?, ogrenci_id, ? FROM ogrenciler WHERE ogrenci_no = ?''',
              [k.kayitId, dersId, k.kayitTarihi, k.ogrenciNo]);
        }
        for (final i in bekleyen) {
          final no = i.ogrenciNo;
          if (no == null) continue;
          if (i.tur == 'ders_ogrenci_ekle') {
            await t.rawInsert('''
              INSERT OR IGNORE INTO ders_ogrenci (kayit_id, ders_id, ogrenci_id, kayit_tarihi)
              SELECT ?, ?, ogrenci_id, ? FROM ogrenciler WHERE ogrenci_no = ?''',
                [await _YerelIdUretici(t).sonraki(), dersId, isoTarih(DateTime.now()), no]);
          } else if (i.tur == 'ders_ogrenci_cikar') {
            await t.rawDelete(
                'DELETE FROM ders_ogrenci WHERE ders_id = ? AND ogrenci_id = (SELECT ogrenci_id FROM ogrenciler WHERE ogrenci_no = ?)',
                [dersId, no]);
          }
        }

        // 2) Oturumlar: sunucudakiler yazılır/güncellenir. Yerelde açık (negatif) bir oturum varken
        //    sunucuda da açık bir oturum varsa (başka cihaz), sunucudakinin durumu telefonda kapalı
        //    tutulur: telefondaki "tek açık oturum" kuralı bozulmasın.
        final sunucuOturum = <int>{};
        for (final o in oturumlar) {
          sunucuOturum.add(o.oturumId);
          var durum = o.acik ? 'OPEN' : 'CLOSED';
          if (durum == 'OPEN') {
            final baskaAcik = await t.query('yoklama_oturumlari',
                columns: ['oturum_id'], where: "ders_id = ? AND durum = 'OPEN' AND oturum_id <> ?", whereArgs: [dersId, o.oturumId]);
            if (baskaAcik.isNotEmpty) durum = 'CLOSED';
          }
          await _yazVeyaGuncelle(t, 'yoklama_oturumlari', 'oturum_id', {
            'oturum_id': o.oturumId,
            'ders_id': dersId,
            'tarih': o.tarih,
            'baslik': o.baslik,
            'aciklama': o.aciklama,
            'durum': durum,
            'olusturma_zamani': o.olusturmaZamani ?? '${o.tarih}T00:00:00',
            'kapanis_zamani': o.kapanisZamani,
          });
        }
        // Sunucuda olmayan (silinmiş) sunucu oturumları gider.
        final yerelPozitif = await t.query('yoklama_oturumlari', columns: ['oturum_id'], where: 'ders_id = ? AND oturum_id > 0', whereArgs: [dersId]);
        for (final x in yerelPozitif) {
          final id = x['oturum_id'] as int;
          if (!sunucuOturum.contains(id)) await t.delete('yoklama_oturumlari', where: 'oturum_id = ?', whereArgs: [id]);
        }
        // Gönderilmemiş kapat / yeniden aç işlemleri üstte kalsın.
        for (final i in bekleyen.where((i) => i.tur == 'oturum_kapat' || i.tur == 'oturum_yeniden_ac')) {
          final id = i.hedefId;
          if (id == null) continue;
          if (i.tur == 'oturum_kapat') {
            await t.update('yoklama_oturumlari', {'durum': 'CLOSED'}, where: 'oturum_id = ?', whereArgs: [id]);
          } else {
            await t.update('yoklama_oturumlari', {'durum': 'CLOSED'},
                where: "ders_id = ? AND durum = 'OPEN' AND oturum_id <> ?", whereArgs: [dersId, id]);
            await t.update('yoklama_oturumlari', {'durum': 'OPEN', 'kapanis_zamani': null}, where: 'oturum_id = ?', whereArgs: [id]);
          }
        }

        // 3) Yoklamalar: sunucudakiler + gönderilmemiş yerel kayıtlar − gönderilmemiş silmeler.
        final bekleyenYoklama = {for (final i in bekleyen.where((i) => i.tur == 'yoklama')) i.hedefId};
        final yerelSatirlar = await t.query('yoklama', columns: ['yoklama_id'], where: 'ders_id = ?', whereArgs: [dersId]);
        for (final x in yerelSatirlar) {
          final id = x['yoklama_id'] as int;
          if (id > 0 || !bekleyenYoklama.contains(id)) await t.delete('yoklama', where: 'yoklama_id = ?', whereArgs: [id]);
        }
        for (final y in yoklamalar) {
          if (y.oturumId == null) continue;
          await t.rawInsert('''
            INSERT OR IGNORE INTO yoklama (yoklama_id, oturum_id, ders_id, ogrenci_id, tarih, kayit_zamani, kaynak)
            SELECT ?, ?, ?, ?, ?, ?, ?
             WHERE EXISTS (SELECT 1 FROM yoklama_oturumlari WHERE oturum_id = ?)
               AND EXISTS (SELECT 1 FROM ogrenciler WHERE ogrenci_id = ?)''', [
            y.yoklamaId,
            y.oturumId,
            dersId,
            y.ogrenciId,
            isoTarih(y.tarih),
            y.kayitZamani == null ? '${isoTarih(y.tarih)}T00:00:00' : isoZamanOfsetli(y.kayitZamani!),
            y.kaynak ?? 'CANLI',
            y.oturumId,
            y.ogrenciId,
          ]);
        }
        for (final i in bekleyen.where((i) => i.tur == 'yoklama_sil')) {
          final oturum = await _cozT(t, 'yoklama_oturumlari', (i.veri['oturumId'] as num?)?.toInt());
          await t.rawDelete('''
            DELETE FROM yoklama WHERE yoklama_id = ?
               OR (oturum_id = ? AND ogrenci_id = (SELECT ogrenci_id FROM ogrenciler WHERE ogrenci_no = ?))''',
              [i.hedefId, oturum, i.ogrenciNo]);
        }
      });

  // =====================================================================================
  //  ÖĞRENİLEN VEKTÖRLER (yalnızca telefonda)
  // =====================================================================================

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

  // =====================================================================================
  //  META
  // =====================================================================================

  Future<String?> metaOku(String k) async {
    final r = await _db.query('meta', where: 'anahtar = ?', whereArgs: [k]);
    return r.isEmpty ? null : r.first['deger'] as String?;
  }

  Future<void> metaYaz(String k, String? v) =>
      _db.insert('meta', {'anahtar': k, 'deger': v}, conflictAlgorithm: ConflictAlgorithm.replace);
}

/// Telefonda yapılan değişikliğin sunucuyla çakıştığı durum (aynı ders kodu, aynı öğrenci no...).
class CakismaHatasi implements Exception {
  CakismaHatasi(this.mesaj);
  final String mesaj;
  @override
  String toString() => mesaj;
}

/// Sunucuya gönderilmeyi bekleyen (ya da sunucunun reddettiği) bir işlem.
class BekleyenIslem {
  BekleyenIslem({
    required this.islemId,
    required this.tur,
    required this.veri,
    this.dersId,
    this.ogrenciNo,
    this.hedefId,
    this.durum = 0,
    this.hata,
    required this.zaman,
  });

  final int islemId;

  /// ders_ekle, ogrenci_kayit, ogrenci_guncelle, ders_ogrenci_ekle, ders_ogrenci_cikar,
  /// oturum_ac, oturum_kapat, oturum_yeniden_ac, yoklama, yoklama_sil
  final String tur;
  final Map<String, dynamic> veri;
  final int? dersId, hedefId;
  final String? ogrenciNo;
  final int durum;
  final String? hata;
  final DateTime zaman;

  static BekleyenIslem satirdan(Map<String, Object?> r) => BekleyenIslem(
        islemId: r['islem_id'] as int,
        tur: r['tur'] as String,
        veri: (jsonDecode(r['veri'] as String) as Map).cast<String, dynamic>(),
        dersId: r['ders_id'] as int?,
        ogrenciNo: r['ogrenci_no'] as String?,
        hedefId: r['hedef_id'] as int?,
        durum: r['durum'] as int,
        hata: r['hata'] as String?,
        zaman: DateTime.tryParse(r['zaman'] as String? ?? '') ?? DateTime.now(),
      );

  /// Ayarlar'daki listede gösterilecek kısa açıklama.
  String get aciklama {
    final ad = (veri['adSoyad'] ?? veri['ogrenciNo'] ?? '').toString();
    final ders = (veri['dersKodu'] ?? '').toString();
    return switch (tur) {
      'yoklama' => '$ad · $ders yoklaması',
      'yoklama_sil' => '$ad · $ders yoklamasının silinmesi',
      'ders_ekle' => 'Ders: ${veri['dersKodu']} · ${veri['dersAdi']}',
      'ogrenci_kayit' => 'Öğrenci kaydı: ${veri['ogrenciNo']} · ${veri['adSoyad']}',
      'ogrenci_guncelle' => 'Öğrenci güncelleme: ${veri['ogrenciNo']}',
      'ders_ogrenci_ekle' => 'Derse ekleme: ${veri['ogrenciNo']}',
      'ders_ogrenci_cikar' => 'Dersten çıkarma: ${veri['ogrenciNo']}',
      'oturum_ac' => 'Oturum açma: ${veri['baslik'] ?? ''} ${veri['tarih'] ?? ''}',
      'oturum_kapat' => 'Oturum kapatma',
      'oturum_yeniden_ac' => 'Oturumu yeniden açma',
      _ => tur,
    };
  }
}

/// Derse kayıtlı öğrenci (GET /courses/{id}/students).
class KayitliOgrenci {
  KayitliOgrenci({this.kayitId, required this.ogrenciNo, required this.kayitTarihi});
  final int? kayitId;
  final String ogrenciNo;

  /// yyyy-MM-dd
  final String kayitTarihi;

  factory KayitliOgrenci.fromJson(Map<String, dynamic> j) => KayitliOgrenci(
        kayitId: (j['kayitId'] as num?)?.toInt(),
        ogrenciNo: (j['ogrenciNo'] ?? '').toString(),
        kayitTarihi: (j['kayitTarihi'] ?? isoTarih(DateTime.now())).toString(),
      );
}

class _YerelIdUretici {
  _YerelIdUretici(this.t);
  final DatabaseExecutor t;

  Future<int> sonraki() async {
    final r = await t.query('meta', where: 'anahtar = ?', whereArgs: ['son_yerel_id']);
    var son = r.isEmpty ? 0 : int.tryParse(r.first['deger'] as String? ?? '') ?? 0;
    // Güvenlik: tablolarda daha küçük bir id varsa onun da altına in.
    if (son == 0) {
      for (final (tablo, pk) in [
        ('dersler', 'ders_id'),
        ('ogrenciler', 'ogrenci_id'),
        ('yoklama_oturumlari', 'oturum_id'),
        ('yoklama', 'yoklama_id'),
      ]) {
        final m = Sqflite.firstIntValue(await t.rawQuery('SELECT MIN($pk) FROM $tablo')) ?? 0;
        if (m < son) son = m;
      }
    }
    final yeni = son - 1;
    await t.insert('meta', {'anahtar': 'son_yerel_id', 'deger': '$yeni'}, conflictAlgorithm: ConflictAlgorithm.replace);
    return yeni;
  }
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

/// Bir öğrencinin bir gün bir oturumda (başta / ortada / sonda) görülmesi. Excel için.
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
