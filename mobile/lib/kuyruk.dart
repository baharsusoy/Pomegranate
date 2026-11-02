import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show DatabaseFactory;

import 'api/api_client.dart';
import 'db/yerel_db.dart';
import 'models/models.dart';
import 'sync/sync_uzak.dart';

export 'db/yerel_db.dart' show YerelYoklama;

/// Tek tuş sync'in sonucu.
class SyncRaporu {
  SyncRaporu({
    this.dersSayisi,
    this.ogrenciSayisi,
    this.gonderilen = 0,
    this.reddedilen = 0,
    this.ertelenen = 0,
    this.bekleyen = 0,
    this.hata,
  });

  /// Sunucudan çekilenler (çekilemediyse null).
  final int? dersSayisi, ogrenciSayisi;
  final int gonderilen, reddedilen, ertelenen, bekleyen;
  final String? hata;

  bool get basarili => hata == null && bekleyen == 0;

  String get ozet {
    final p = <String>[
      if (dersSayisi != null) '$dersSayisi ders, $ogrenciSayisi öğrenci alındı',
      if (gonderilen > 0) '$gonderilen yoklama gönderildi',
      if (reddedilen > 0) '$reddedilen yoklama reddedildi',
      if (ertelenen > 0) '$ertelenen eski yoklama bekliyor',
      if (bekleyen > 0) '$bekleyen yoklama gönderilemedi',
    ];
    if (hata != null) return p.isEmpty ? hata! : '${p.join(', ')} · $hata';
    return p.isEmpty ? 'Her şey güncel' : p.join(', ');
  }
}

/// Telefondaki veritabanı (SQLite) ile sunucu arasındaki sync ve çevrimdışı yoklama kuyruğu.
///
/// - Kiosk sunucuya ulaşamazsa yoklamayı buraya yazar ([ekle]).
/// - [senkronize] tek tuşla önce sunucudan dersleri/öğrencileri çeker, sonra bekleyenleri gönderir.
/// - Sunucu tarafı [SyncUzak] arkasında; yeni sync endpoint'leri gelince sadece o değişir.
class YoklamaKuyrugu extends ChangeNotifier {
  YoklamaKuyrugu._();
  static final YoklamaKuyrugu instance = YoklamaKuyrugu._();

  static const _mSonCekim = 'son_cekim';
  static const _mSonSync = 'son_sync';

  YerelDb? _db;
  final List<YerelYoklama> _bekleyen = [];
  final List<YerelYoklama> _reddedilen = [];
  DateTime? _sonCekim, _sonSync;
  bool _gonderiyor = false;
  Timer? _zamanlayici;

  YerelDb get db => _db ?? (throw StateError('YoklamaKuyrugu.yukle() çağrılmadı'));

  /// Gönderilmeyi bekleyen tüm yoklamalar.
  List<YerelYoklama> get hepsi => List.unmodifiable(_bekleyen);
  List<YerelYoklama> get bugunku => _bekleyen.where((b) => b.bugun).toList();

  /// Önceki günlerden kalan, henüz gönderilmemiş yoklamalar.
  List<YerelYoklama> get gunuGecmis => _bekleyen.where((b) => !b.bugun).toList();

  /// Sunucunun reddettiği yoklamalar (ör. öğrenci silinmiş). Tekrar denenmez.
  List<YerelYoklama> get reddedilen => List.unmodifiable(_reddedilen);

  /// Bu derste bugün alınmış, bekleyen yoklama sayısı (kiosk sayacı için).
  int bekleyenSayisi(int dersId) => _bekleyen.where((b) => b.bugun && b.dersId == dersId).length;

  /// Şu anki sync yöntemiyle eski günlerin kayıtları gönderilebiliyor mu?
  bool get eskilerGonderilebilir => yeniSyncEndpointleriVar;

  DateTime? get onbellekZamani => _sonCekim;
  DateTime? get sonSync => _sonSync;
  bool get gonderiyor => _gonderiyor;

  /// Veritabanını açar. [factory]/[yol] yalnızca testler için.
  Future<void> yukle({DatabaseFactory? factory, String? yol}) async {
    if (_db != null && (factory != null || yol != null)) {
      await _db!.kapat();
      _db = null;
    }
    _db ??= await YerelDb.ac(factory: factory, yol: yol);
    await _eskiKuyruguTasi();
    unawaited(db.eskiGonderilenleriSil());
    _sonCekim = DateTime.tryParse(await db.metaOku(_mSonCekim) ?? '');
    _sonSync = DateTime.tryParse(await db.metaOku(_mSonSync) ?? '');
    await _yenile();
  }

  Future<void> _yenile() async {
    _bekleyen
      ..clear()
      ..addAll(await db.bekleyenler());
    _reddedilen
      ..clear()
      ..addAll(await db.reddedilenler());
    notifyListeners();
  }

  /// Önceki sürüm kuyruğu ve öğrenci önbelleğini SharedPreferences'ta tutuyordu; bir kez SQLite'a taşınır.
  Future<void> _eskiKuyruguTasi() async {
    final prefs = await SharedPreferences.getInstance();
    final eski = prefs.getStringList('kuyruk_v1');
    if (eski != null) {
      for (final s in eski) {
        try {
          final j = jsonDecode(s) as Map<String, dynamic>;
          await db.yoklamaEkle(YerelYoklama(
            dersId: (j['dersId'] as num).toInt(),
            dersKodu: (j['dersKodu'] ?? '') as String,
            ogrenciNo: (j['ogrenciNo'] ?? '') as String,
            adSoyad: (j['adSoyad'] ?? '') as String,
            zaman: DateTime.parse(j['zaman'] as String),
          ));
        } catch (_) {}
      }
      await prefs.remove('kuyruk_v1');
    }
    final ogr = prefs.getString('ogrenci_onbellek_v1');
    if (ogr != null) {
      try {
        final l = (jsonDecode(ogr) as List).map((e) => Ogrenci.fromJson(e as Map<String, dynamic>)).toList();
        await db.ogrencileriYaz(l);
        final z = prefs.getString('ogrenci_onbellek_zaman') ?? DateTime.now().toIso8601String();
        await db.metaYaz(_mSonCekim, z);
      } catch (_) {}
      await prefs.remove('ogrenci_onbellek_v1');
      await prefs.remove('ogrenci_onbellek_zaman');
    }
  }

  /// Bugün bu derste bu öğrenci zaten kuyrukta mı?
  bool kuyrukta(int dersId, String ogrenciNo) =>
      _bekleyen.any((b) => b.bugun && b.dersId == dersId && b.ogrenciNo == ogrenciNo);

  /// Kuyruğa ekler. Aynı gün aynı ders/öğrenci zaten varsa false döner.
  Future<bool> ekle(Ders ders, Ogrenci o, {DateTime? zaman}) async {
    final eklendi = await db.yoklamaEkle(YerelYoklama(
      dersId: ders.dersId,
      dersKodu: ders.dersKodu,
      ogrenciNo: o.ogrenciNo,
      adSoyad: o.adSoyad,
      zaman: zaman ?? DateTime.now(),
    ));
    if (eklendi) await _yenile();
    return eklendi;
  }

  /// Bekleyenleri göndermeyi dener. (gönderilen, hâlâ gönderilebilir bekleyen) döner.
  Future<(int, int)> gonder(ApiClient api) async {
    final s = await _gonder(SyncUzak(api));
    return (s.kabul.length, _gonderilebilirSayisi);
  }

  int get _gonderilebilirSayisi => eskilerGonderilebilir ? _bekleyen.length : bugunku.length;

  Future<GonderimSonucu> _gonder(SyncUzak uzak) async {
    if (_gonderiyor || _bekleyen.isEmpty) return GonderimSonucu();
    _gonderiyor = true;
    notifyListeners();
    try {
      final s = await uzak.gonder(List.of(_bekleyen));
      await db.gonderildiIsaretle(s.kabul);
      for (final e in s.red.entries) {
        await db.hataYaz(e.key, e.value);
      }
      return s;
    } finally {
      _gonderiyor = false;
      await _yenile();
    }
  }

  /// TEK TUŞ SYNC: önce sunucudan ders/öğrenci çeker (pull), sonra bekleyen yoklamaları gönderir (push).
  Future<SyncRaporu> senkronize(ApiClient api, {SyncUzak? uzak}) async {
    final u = uzak ?? SyncUzak(api);
    int? ders, ogr;
    String? hata;
    try {
      final c = await u.cek();
      await db.dersleriYaz(c.dersler);
      await db.ogrencileriYaz(c.ogrenciler);
      _sonCekim = DateTime.now();
      await db.metaYaz(_mSonCekim, _sonCekim!.toIso8601String());
      ders = c.dersler.length;
      ogr = c.ogrenciler.length;
    } on ApiException catch (e) {
      hata = e.message;
    }

    var gonderilen = 0, red = 0, ertelenen = 0;
    if (hata == null) {
      try {
        final s = await _gonder(u);
        gonderilen = s.kabul.length;
        red = s.red.length;
        ertelenen = s.ertelendi.length;
        if (s.baglantiKoptu) hata = 'Gönderim sırasında bağlantı koptu';
      } on ApiException catch (e) {
        hata = e.message;
      }
    }

    if (hata == null) {
      _sonSync = DateTime.now();
      await db.metaYaz(_mSonSync, _sonSync!.toIso8601String());
    }
    notifyListeners();
    return SyncRaporu(
      dersSayisi: ders,
      ogrenciSayisi: ogr,
      gonderilen: gonderilen,
      reddedilen: red,
      ertelenen: ertelenen,
      bekleyen: _bekleyen.length - ertelenen,
      hata: hata,
    );
  }

  Future<void> gunuGecmisleriSil() async {
    await db.yoklamaSil(gunuGecmis.map((b) => b.id));
    await _yenile();
  }

  Future<void> reddedilenleriSil() async {
    await db.yoklamaSil(_reddedilen.map((b) => b.id));
    await _yenile();
  }

  /// Uygulama açıkken arka planda periyodik gönderim.
  void otomatikBaslat(ApiClient Function() api) {
    _zamanlayici?.cancel();
    _zamanlayici = Timer.periodic(const Duration(seconds: 20), (_) {
      if (_gonderilebilirSayisi > 0) unawaited(gonder(api()));
    });
  }

  void durdur() {
    _zamanlayici?.cancel();
    _zamanlayici = null;
  }

  // ---------- Telefondaki ders/öğrenci kopyası ----------

  Future<void> ogrencileriSakla(List<Ogrenci> l) async {
    await db.ogrencileriYaz(l);
    _sonCekim = DateTime.now();
    await db.metaYaz(_mSonCekim, _sonCekim!.toIso8601String());
    notifyListeners();
  }

  Future<List<Ogrenci>?> onbellektekiOgrenciler() async {
    if (_sonCekim == null) return null;
    return db.ogrenciler();
  }

  /// Sunucudan öğrencileri çeker ve telefona yazar; ulaşılamazsa telefondakini döner.
  /// (liste, telefondan mı geldi) döner. İkisi de yoksa hatayı fırlatır.
  Future<(List<Ogrenci>, bool)> ogrencilerOnbellekli(ApiClient api) async {
    try {
      final l = await api.ogrenciler();
      unawaited(ogrencileriSakla(l));
      return (l, false);
    } on ApiException catch (e) {
      if (!e.baglanti) rethrow;
      final c = await onbellektekiOgrenciler();
      if (c == null) rethrow;
      return (c, true);
    }
  }

  /// Dersler için aynısı.
  Future<(List<Ders>, bool)> derslerOnbellekli(ApiClient api) async {
    try {
      final l = await api.dersler();
      unawaited(db.dersleriYaz(l));
      return (l, false);
    } on ApiException catch (e) {
      if (!e.baglanti) rethrow;
      final c = await db.dersler();
      if (c.isEmpty && _sonCekim == null) rethrow;
      return (c, true);
    }
  }
}
