import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' show DatabaseFactory;

import 'api/api_client.dart';
import 'db/yerel_db.dart';
import 'models/models.dart';
import 'sync/sync_uzak.dart';

export 'db/yerel_db.dart' show YerelYoklama, OturumKaydi;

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
/// - Ekranlar yalnızca buradan (SQLite) okur; sunucu kapalıyken de uygulama açılır.
/// - [senkronize] tek tuşla sunucudan ders/öğrenci/geçmiş çeker ve bekleyenleri gönderir.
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

  /// Şu anki sync yöntemiyle eski günlerin kayıtları gönderilebiliyor mu? Oturum destekli backend'de
  /// evet. Sunucu henüz yoklanmadıysa da evet sayılır (bir kez denenir; eski backend'se öğrenilir).
  bool get eskilerGonderilebilir {
    if (yeniSyncEndpointleriVar) return true;
    final url = _sonUrl;
    return url == null || OturumluSyncUzak.destekliyor(url) != false;
  }

  /// Son kullanılan sunucu adresi ([eskilerGonderilebilir] için).
  String? _sonUrl;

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
    _sonUrl = api.baseUrl;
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

  Future<SyncRaporu>? _calisanSync;
  bool get senkronizeEdiliyor => _calisanSync != null;

  /// TEK TUŞ SYNC:
  /// 1. sunucudan ders/öğrenci çeker (pull),
  /// 2. bekleyen yoklamaları gönderir (push),
  /// 3. her dersin yoklama geçmişini ve kayıtlı öğrencilerini çeker (ekranlar telefondan okusun diye).
  /// Aynı anda ikinci kez çağrılırsa çalışan sync'in sonucunu bekler.
  Future<SyncRaporu> senkronize(ApiClient api, {SyncUzak? uzak}) {
    _sonUrl = api.baseUrl;
    return _calisanSync ??= _senkronize(uzak ?? SyncUzak(api)).whenComplete(() => _calisanSync = null);
  }

  Future<SyncRaporu> _senkronize(SyncUzak u) async {
    notifyListeners();
    int? ders, ogr;
    String? hata;
    List<Ders> dersler = const [];
    try {
      final c = await u.cek();
      await db.dersleriYaz(c.dersler);
      await db.ogrencileriYaz(c.ogrenciler);
      _sonCekim = DateTime.now();
      await db.metaYaz(_mSonCekim, _sonCekim!.toIso8601String());
      dersler = c.dersler;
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
      try {
        for (final d in dersler) {
          await db.gecmisYaz(d.dersId, await u.gecmis(d.dersId));
          final kayitli = await u.dersOgrencileri(d.dersId); // eski backend'de null: dokunma
          if (kayitli != null) await db.dersOgrencileriYaz(d.dersId, kayitli);
        }
        await db.sahipsizGecmisiSil();
      } on ApiException catch (e) {
        hata = 'Yoklama geçmişi alınamadı: ${e.message}';
      }
    }

    if (hata == null) {
      _sonSync = DateTime.now();
      await db.metaYaz(_mSonSync, _sonSync!.toIso8601String());
    }
    await _yenile();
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

  // ---------- Ekranların okuduğu yerel veri (sunucuya gitmez) ----------

  /// Telefonda hiç veri yok mu? (İlk açılış: bir kez sunucu açıkken sync gerekir.)
  bool get hicSenkronizeEdilmedi => _sonCekim == null;

  Future<List<Ders>> dersler() => db.dersler();
  Future<List<Ogrenci>> ogrenciler() => db.ogrenciler();
  Future<Ogrenci?> ogrenci(String no) => db.ogrenci(no);

  /// Sunucudaki geçmiş + telefonda alınıp henüz görünmeyen yoklamalar.
  Future<List<YoklamaKaydi>> kayitlar({int? dersId, String? ogrenciNo, DateTime? gun}) =>
      db.kayitlar(dersId: dersId, ogrenciNo: ogrenciNo, gun: gun);

  /// Derse kayıtlı öğrenciler (telefondan).
  Future<List<Ogrenci>> dersOgrencileri(int dersId) => db.dersOgrencileri(dersId);

  /// Kiosk'un yüz karşılaştıracağı öğrenciler: derse kayıtlı olanlar. Derse henüz kimse
  /// atanmamışsa (geçiş dönemi) tüm öğrenciler. (liste, sadece kayıtlılar mı) döner.
  // ---------- Oturumlar (başta / ortada / sonda) — yalnızca telefonda ----------

  /// Öğrenciyi bugünün [oturum]'una yazar. Zaten varsa false.
  Future<bool> oturumEkle(Ders ders, Ogrenci o, int oturum, {DateTime? zaman}) {
    final z = zaman ?? DateTime.now();
    return db.oturumEkle(OturumKaydi(
      dersId: ders.dersId,
      ogrenciNo: o.ogrenciNo,
      adSoyad: o.adSoyad,
      gun: isoTarih(z),
      oturum: oturum,
      zaman: z,
    ));
  }

  Future<Map<int, int>> oturumSayilari(int dersId, DateTime gun) => db.oturumSayilari(dersId, isoTarih(gun));
  Future<Set<String>> oturumdakiler(int dersId, DateTime gun, int oturum) =>
      db.oturumdakiler(dersId, isoTarih(gun), oturum);
  Future<List<OturumKaydi>> oturumKayitlari(int dersId) => db.oturumKayitlari(dersId);

  /// Hocanın onayladığı yüzün canlı görüntü vektörü (yalnızca telefonda; tanımaya katılır).
  Future<void> ogrenilenEkle(String ogrenciNo, List<double> vektor) => db.ogrenilenEkle(ogrenciNo, vektor);
  Future<Map<String, List<List<double>>>> ogrenilenler() => db.ogrenilenler();

  /// O gün bu derste bitirilen en son oturum (hiç yoksa 0).
  Future<int> bitenOturum(int dersId, DateTime gun) async =>
      int.tryParse(await db.metaOku('oturum_bitti:$dersId:${isoTarih(gun)}') ?? '') ?? 0;

  /// [oturum]'u bitti olarak kaydeder (geri gitmez: daha büyük bir oturum bitmişse o kalır).
  Future<void> oturumuBitir(int dersId, DateTime gun, int oturum) async {
    final simdiki = await bitenOturum(dersId, gun);
    if (oturum > simdiki) await db.metaYaz('oturum_bitti:$dersId:${isoTarih(gun)}', '$oturum');
  }

  Future<(List<Ogrenci>, bool)> kioskAdaylari(int dersId) async {
    final kayitli = await db.dersOgrencileri(dersId);
    if (kayitli.isNotEmpty) return (kayitli, true);
    return (await db.ogrenciler(), false);
  }

  /// Derse öğrenci ekler (sunucu gerekir), sonra telefona da yazar.
  Future<void> derseEkle(ApiClient api, int dersId, String ogrenciNo) async {
    await api.derseOgrenciEkle(dersId, ogrenciNo);
    await db.dersOgrenciEkle(dersId, ogrenciNo);
    notifyListeners();
  }

  /// Öğrenciyi dersten çıkarır (sunucu gerekir), sonra telefondan da.
  Future<void> derstenCikar(ApiClient api, int dersId, String ogrenciNo) async {
    await api.derstenOgrenciCikar(dersId, ogrenciNo);
    await db.dersOgrenciSil(dersId, ogrenciNo);
    notifyListeners();
  }

  /// Bu öğrencinin bu derste bugün yoklaması var mı (sunucuda ya da telefonda)?
  Future<bool> bugunVar(int dersId, String ogrenciNo) async =>
      (await db.kayitlar(dersId: dersId, ogrenciNo: ogrenciNo, gun: DateTime.now())).isNotEmpty;

  // ---------- Sunucuda yapılan değişiklikleri telefona da yaz ----------

  Future<void> dersEklendi(Ders d) async {
    await db.dersYaz(d);
    notifyListeners();
  }

  Future<void> dersSilindi(int dersId) async {
    await db.dersSil(dersId);
    await _yenile();
  }

  Future<void> ogrenciKaydedildi(Ogrenci o) async {
    await db.ogrenciYaz(o);
    notifyListeners();
  }

  Future<void> ogrenciSilindi(String no) async {
    await db.ogrenciSil(no);
    await _yenile();
  }

  /// Listeden bir yoklama kaydını siler. Sunucudaki kayıtsa önce sunucudan silinir.
  /// Öğrencinin o günkü oturum kayıtları (başta / ortada / sonda) da telefondan silinir: yoksa
  /// oturum sayıları ve Excel onu VAR göstermeye devam eder, tekrar taranınca da yeniden yazılmaz.
  Future<void> kayitSil(ApiClient api, YoklamaKaydi k) async {
    if (k.yerel) {
      await db.yoklamaSil([k.yerelId!]);
    } else {
      await api.yoklamaSil(k.yoklamaId);
      await db.gecmisKaydiSil(k.yoklamaId);
    }
    await db.oturumKayitlariniSil(k.dersId, k.ogrenciNo, isoTarih(k.tarih));
    await _yenile();
  }

  /// Telefondaki öğrenci kopyası (hiç çekilmediyse null). Eski sürümden taşıma testinde kullanılır.
  Future<List<Ogrenci>?> onbellektekiOgrenciler() async {
    if (_sonCekim == null) return null;
    return db.ogrenciler();
  }
}
