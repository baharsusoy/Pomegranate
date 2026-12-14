import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'api/api_client.dart';
import 'db/yerel_db.dart';
import 'models/models.dart';
import 'sync/sync_uzak.dart';

export 'db/yerel_db.dart' show OturumKaydi, BekleyenIslem, CakismaHatasi;

/// Tek tuş senkronun sonucu.
class SyncRaporu {
  SyncRaporu({
    this.dersSayisi,
    this.ogrenciSayisi,
    this.gonderilen = 0,
    this.reddedilen = 0,
    this.ertelenen = 0,
    this.bekleyen = 0,
    this.uyarilar = const [],
    this.hata,
    this.girisGerekli = false,
  });

  /// Sunucudan çekilenler (çekilemediyse null).
  final int? dersSayisi, ogrenciSayisi;
  final int gonderilen, reddedilen, ertelenen, bekleyen;
  final List<String> uyarilar;
  final String? hata;

  /// Token yok ya da süresi dolmuş: tekrar giriş yapılmalı.
  final bool girisGerekli;

  bool get basarili => hata == null && bekleyen == 0;

  String get ozet {
    final p = <String>[
      if (dersSayisi != null) '$dersSayisi ders, $ogrenciSayisi öğrenci alındı',
      if (gonderilen > 0) '$gonderilen değişiklik gönderildi',
      if (reddedilen > 0) '$reddedilen değişiklik reddedildi',
      if (ertelenen > 0) '$ertelenen değişiklik bekletildi',
      if (uyarilar.isNotEmpty) uyarilar.first,
    ];
    if (hata != null) return p.isEmpty ? hata! : '${p.join(', ')} · $hata';
    return p.isEmpty ? 'Her şey güncel' : p.join(', ');
  }
}

/// Telefondaki veritabanı ile sunucu arasındaki her şey. Ekranlar yalnızca buradan okur ve yazar;
/// her değişiklik önce telefona yazılır ve sunucuya gönderilmek üzere sıraya girer. Sunucu
/// kapalıyken de uygulama tamamen çalışır.
class YoklamaKuyrugu extends ChangeNotifier {
  YoklamaKuyrugu._();
  static final YoklamaKuyrugu instance = YoklamaKuyrugu._();

  static const _mSonCekim = 'son_cekim';
  static const _mSonSync = 'son_sync';

  YerelDb? _db;
  int? _hocaId;
  List<BekleyenIslem> _reddedilen = [];
  int _bekleyenSayisi = 0;
  DateTime? _sonCekim, _sonSync;
  bool _gonderiyor = false;
  Timer? _zamanlayici;

  YerelDb get db => _db ?? (throw StateError('YoklamaKuyrugu.yukle() çağrılmadı'));
  bool get acik => _db != null;
  int? get hocaId => _hocaId;

  /// Sunucuya gönderilmeyi bekleyen değişiklik sayısı.
  int get bekleyenSayisi => _bekleyenSayisi;

  /// Sunucunun reddettiği değişiklikler (tekrar denenmez).
  List<BekleyenIslem> get reddedilen => List.unmodifiable(_reddedilen);

  DateTime? get onbellekZamani => _sonCekim;
  DateTime? get sonSync => _sonSync;
  bool get gonderiyor => _gonderiyor;

  /// Telefonda hiç sunucu verisi yok mu? (İlk açılış: bir kez sunucu açıkken senkron gerekir.)
  bool get hicSenkronizeEdilmedi => _sonCekim == null;

  /// Hocanın veritabanını açar (`pomegranate_h<hocaId>.db`). Eski sürümün tek dosyası
  /// (`pomegranate.db`) varsa ilk giriş yapan hocaya bir kez taşınır; önce yedeği alınır.
  /// [factory]/[yol] yalnızca testler için.
  Future<void> yukle({required Hoca hoca, DatabaseFactory? factory, String? yol}) async {
    await kapat();
    if (yol == null) await _eskiDosyayiTasi(hoca.hocaId, factory ?? databaseFactory);
    _db = await YerelDb.ac(factory: factory, yol: yol, dosyaAdi: 'pomegranate_h${hoca.hocaId}.db');
    _hocaId = hoca.hocaId;
    await db.hocaYaz(hoca);
    _sonCekim = DateTime.tryParse(await db.metaOku(_mSonCekim) ?? '');
    _sonSync = DateTime.tryParse(await db.metaOku(_mSonSync) ?? '');
    await _yenile();
  }

  Future<void> kapat() async {
    durdur();
    final d = _db;
    _db = null;
    _hocaId = null;
    _sonCekim = null;
    _sonSync = null;
    _reddedilen = [];
    _bekleyenSayisi = 0;
    await d?.kapat();
  }

  static Future<void> _eskiDosyayiTasi(int hocaId, DatabaseFactory f) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('v5_tasindi') == true) return;
      final dir = await f.getDatabasesPath();
      final eski = File(p.join(dir, 'pomegranate.db'));
      final yeni = File(p.join(dir, 'pomegranate_h$hocaId.db'));
      if (await eski.exists() && !await yeni.exists()) {
        await eski.copy(p.join(dir, 'pomegranate_v5_yedek.db'));
        await eski.copy(yeni.path); // açılınca v5 → v6 yükseltmesi çalışır
      }
      await prefs.setBool('v5_tasindi', true);
    } catch (e) {
      debugPrint('Eski veritabanı taşınamadı: $e');
    }
  }

  Future<void> _yenile() async {
    if (_db == null) return;
    _bekleyenSayisi = await db.islemSayisi();
    _reddedilen = await db.islemler(durum: 2);
    notifyListeners();
  }

  // =====================================================================================
  //  SENKRON
  // =====================================================================================

  /// Gönderimler sırayla çalışır (arka plan zamanlayıcısı ile elle senkron aynı anda göndermesin).
  Future<void> _kilit = Future.value();
  Future<T> _sirayla<T>(Future<T> Function() f) {
    final c = Completer<T>();
    _kilit = _kilit.then((_) async {
      try {
        c.complete(await f());
      } catch (e, st) {
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  /// Bekleyen değişiklikleri göndermeyi dener (çekim yapmaz). Gönderilen sayısını döner.
  Future<int> gonder(ApiClient api) async {
    if (_db == null || _gonderiyor || _bekleyenSayisi == 0 || api.token == null) return 0;
    _gonderiyor = true;
    notifyListeners();
    try {
      final s = await _sirayla(() => Senkron(api, db).gonder());
      return s.gonderilen;
    } finally {
      _gonderiyor = false;
      await _yenile();
    }
  }

  Future<SyncRaporu>? _calisanSync;
  bool get senkronizeEdiliyor => _calisanSync != null;

  /// TEK TUŞ SENKRON: önce telefondaki değişiklikler gönderilir, sonra sunucudaki güncel durum
  /// çekilir (gönderilemeyenler telefonda korunur). Aynı anda ikinci kez çağrılırsa çalışanın
  /// sonucunu bekler.
  Future<SyncRaporu> senkronize(ApiClient api) {
    if (_db == null) return Future.value(SyncRaporu(hata: 'Giriş yapılmadı', girisGerekli: true));
    if (api.token == null) {
      return Future.value(SyncRaporu(hata: 'Senkron için tekrar giriş yapın', girisGerekli: true, bekleyen: _bekleyenSayisi));
    }
    return _calisanSync ??= _senkronize(api).whenComplete(() => _calisanSync = null);
  }

  Future<SyncRaporu> _senkronize(ApiClient api) async {
    notifyListeners();
    final sk = Senkron(api, db);
    final uyarilar = <String>[];
    var gonderilen = 0, red = 0, ertelenen = 0;
    int? ders, ogr;
    String? hata;
    var giris = false;

    _gonderiyor = true;
    try {
      final g = await _sirayla(sk.gonder);
      gonderilen = g.gonderilen;
      red = g.reddedilen;
      ertelenen = g.ertelenen;
      uyarilar.addAll(g.uyarilar);
      if (g.baglantiKoptu) hata = 'Sunucuya ulaşılamadı';
      if (g.yetkisiz) {
        hata = 'Oturumun süresi doldu; tekrar giriş yapın';
        giris = true;
      }
    } on ApiException catch (e) {
      hata = e.message;
    } finally {
      _gonderiyor = false;
    }

    if (hata == null) {
      try {
        final c = await sk.cek();
        ders = c.dersSayisi;
        ogr = c.ogrenciSayisi;
        uyarilar.addAll(c.uyarilar);
        _sonCekim = DateTime.now();
        await db.metaYaz(_mSonCekim, _sonCekim!.toIso8601String());
      } on ApiException catch (e) {
        hata = e.baglanti ? 'Sunucuya ulaşılamadı' : 'Sunucudan alınamadı: ${e.message}';
        if (e.yetkisiz) {
          hata = 'Oturumun süresi doldu; tekrar giriş yapın';
          giris = true;
        }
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
      bekleyen: _bekleyenSayisi,
      uyarilar: uyarilar,
      hata: hata,
      girisGerekli: giris,
    );
  }

  Future<void> reddedilenleriSil() async {
    await db.reddedilenleriSil();
    await _yenile();
  }

  /// Uygulama açıkken arka planda periyodik gönderim.
  void otomatikBaslat(ApiClient Function() api) {
    _zamanlayici?.cancel();
    _zamanlayici = Timer.periodic(const Duration(seconds: 20), (_) {
      if (_bekleyenSayisi > 0) unawaited(gonder(api()).then((_) {}, onError: (_) {}));
    });
  }

  void durdur() {
    _zamanlayici?.cancel();
    _zamanlayici = null;
  }

  // =====================================================================================
  //  OKUMA
  // =====================================================================================

  Future<List<Ders>> dersler() => db.dersler();
  Future<List<Ogrenci>> ogrenciler() => db.ogrenciler();
  Future<Ogrenci?> ogrenci(String no) => db.ogrenci(no);

  /// (ders, öğrenci, gün) başına bir satır.
  Future<List<YoklamaKaydi>> kayitlar({int? dersId, String? ogrenciNo, DateTime? gun}) =>
      db.kayitlar(dersId: dersId, ogrenciNo: ogrenciNo, gun: gun);

  Future<List<Ogrenci>> dersOgrencileri(int dersId) => db.dersOgrencileri(dersId);

  /// Gezici yoklamanın yüz karşılaştıracağı öğrenciler: derse kayıtlı olanlar. Derse henüz kimse
  /// atanmamışsa tüm öğrenciler (sunucu da o durumda herkesi kabul ediyor).
  Future<(List<Ogrenci>, bool)> kioskAdaylari(int dersId) async {
    final kayitli = await db.dersOgrencileri(dersId);
    if (kayitli.isNotEmpty) return (kayitli, true);
    return (await db.ogrenciler(), false);
  }

  // =====================================================================================
  //  DEĞİŞİKLİKLER (internetsiz yapılabilir; sunucuya sırayla gider)
  // =====================================================================================

  Future<T> _degistir<T>(Future<T> Function() f) async {
    final r = await f();
    await _yenile();
    return r;
  }

  /// Ders ekler (hoca: giriş yapan). Aynı kod telefonda varsa [CakismaHatasi].
  Future<Ders> dersEkle(String kod, String ad) => _degistir(() => db.dersEkle(kod, ad, hocaId: _hocaId));

  /// Öğrenci kaydeder. Numara telefonda varsa [CakismaHatasi].
  Future<Ogrenci> ogrenciKaydet(String no, String adSoyad, String? yuzVeri) =>
      _degistir(() => db.ogrenciEkle(no, adSoyad, yuzVeri));

  Future<Ogrenci?> ogrenciGuncelle(String no, {String? adSoyad, String? yuzVeri}) =>
      _degistir(() => db.ogrenciGuncelle(no, adSoyad: adSoyad, yuzVeri: yuzVeri));

  Future<bool> derseEkle(int dersId, String ogrenciNo) => _degistir(() => db.dersOgrenciEkle(dersId, ogrenciNo));

  Future<void> derstenCikar(int dersId, String ogrenciNo) => _degistir(() => db.dersOgrenciSil(dersId, ogrenciNo));

  /// Dersi siler. Sunucudaki ders için internet gerekir (bağlı bütün oturum ve yoklamalar
  /// sunucudan da silinir, geri alınamaz). Telefonda oluşturulup gönderilmemiş ders internetsiz
  /// silinir. Sunucuda silinen yoklama sayısını döner.
  Future<int> dersSil(ApiClient api, Ders d) async {
    var n = 0;
    if (!d.yerel) n = await api.dersSil(d.dersId);
    await _degistir(() => db.dersSil(d.dersId));
    return n;
  }

  /// Öğrenciyi siler. Sunucudaki öğrenci için internet ve ADMIN yetkisi gerekir. Telefonda
  /// kaydedilip gönderilmemiş öğrenci internetsiz silinir.
  Future<void> ogrenciSil(ApiClient api, Ogrenci o) async {
    if (!o.yerel) await api.ogrenciSil(o.ogrenciNo);
    await _degistir(() => db.ogrenciSil(o.ogrenciNo));
  }

  /// Listeden bir yoklama kaydını (öğrencinin o günkü bütün oturumlarıyla) siler.
  Future<void> kayitSil(YoklamaKaydi k) =>
      _degistir(() => db.yoklamalariSil(k.dersId, k.ogrenciNo, isoTarih(k.tarih)));

  // ---------- Oturumlar (başta / ortada / sonda) ----------

  /// Öğrenciyi bugünün [oturum]'una VAR yazar (oturum yoksa açılır). Zaten varsa false.
  Future<bool> oturumaYaz(Ders ders, Ogrenci o, int oturum, {DateTime? zaman}) =>
      _degistir(() => db.oturumaYaz(ders, o, oturum, zaman: zaman));

  Future<Map<int, int>> oturumSayilari(int dersId, DateTime gun) => db.oturumSayilari(dersId, isoTarih(gun));
  Future<Set<String>> oturumdakiler(int dersId, DateTime gun, int oturum) =>
      db.oturumdakiler(dersId, isoTarih(gun), oturum);
  Future<List<OturumKaydi>> oturumKayitlari(int dersId) => db.oturumKayitlari(dersId);

  /// O gün bu derste bitirilen en son oturum (hiç yoksa 0).
  Future<int> bitenOturum(int dersId, DateTime gun) async =>
      int.tryParse(await db.metaOku('oturum_bitti:$dersId:${isoTarih(gun)}') ?? '') ?? 0;

  /// [oturum]'u bitirir: oturum kapatılır (sunucuda da kapanır), "bitti" bilgisi geri gitmez.
  Future<void> oturumuBitir(int dersId, DateTime gun, int oturum) async {
    await db.oturumuKapat(dersId, gun, oturum);
    final simdiki = await bitenOturum(dersId, gun);
    if (oturum > simdiki) await db.metaYaz('oturum_bitti:$dersId:${isoTarih(gun)}', '$oturum');
    await _yenile();
  }

  // ---------- Öğrenilen vektörler (yalnızca telefonda) ----------

  Future<void> ogrenilenEkle(String ogrenciNo, List<double> vektor) => db.ogrenilenEkle(ogrenciNo, vektor);
  Future<Map<String, List<List<double>>>> ogrenilenler() => db.ogrenilenler();
}
