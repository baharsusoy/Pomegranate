import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api_client.dart';
import '../face/akis_tespit.dart';
import '../face/face_service.dart';
import '../face/gezici_tanima.dart';
import '../face/teshis_kaydi.dart';
import '../face/yuz_girdisi.dart';
import '../face/zaman_siniri.dart';
import '../kuyruk.dart';
import '../models/models.dart';
import '../rapor/oturum_excel.dart' show oturumSayisi;
import '../rapor/oturum_paylas.dart';
import '../settings.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';
import '../widgets/yuz_kutulari.dart';
import 'ogrenci_secici.dart';

/// 4 · Gezici yoklama — hoca telefonu elinde gezdirir; karedeki herkes aynı anda taranır.
///
/// * Her yüzün etrafına kutu çizilir. Yeşil = emin (adı yazar, VAR işaretlenir),
///   turuncu = tahmin ("Ad?" — dokununca onay sorulur), kırmızı = tanınmadı ("?"),
///   beyaz = taranıyor, soluk = çok uzak / yan ("yaklaş").
/// * "Emin" için aynı kişiye birkaç karede güçlü oy gerekir; tek bulanık kare yetmez.
/// * Aynı öğrenci aynı anda iki yüze verilmez.
/// * Bir derste 3 oturum var (başta / ortada / sonda). Her oturum telefonda ayrı kaydedilir
///   (sunucuya gitmez). "Oturumu bitir" Excel'i paylaştırır ve sonraki oturuma geçer;
///   ekran bitirilmemiş ilk oturumdan açılır. Üstteki seçiciyle elle de değiştirilebilir.
/// * Sunucuya giden günlük yoklama değişmedi: öğrenci bugün ilk görüldüğünde bir kez VAR yazılır,
///   önce telefona, sonra arka planda sunucuya.
/// * Kareler bellekte işlenir, hiçbir kare diske yazılmaz. Canlılık kontrolü bu modda yok.
class GeziciScreen extends StatefulWidget {
  const GeziciScreen({super.key, required this.ders});

  final Ders ders;

  @override
  State<GeziciScreen> createState() => _GeziciScreenState();
}

class _GeziciScreenState extends State<GeziciScreen> with WidgetsBindingObserver {
  // Tanıma ayarları
  static const _karedeEnFazlaTanima = 2; // bir karede en fazla kaç yüze model çalışır
  static const _minYuzGenisligi = 56.0; // dik görüntüde piksel; daha küçüğü "yaklaş"
  static const _maxYaw = 20.0; // derece; daha yana dönük yüz oy vermez (30°'den indirildi)

  /// Saniyede en fazla kaç kare işlenir (yüz tespiti + tanıma). Telefon bir kareyi bitirir bitirmez
  /// yenisine geçmesin, işlemci dinlensin: ısınmayı en çok bu azaltır. Önizleme yine akıcı kalır.
  /// Kesinleşme yavaş gelirse 12–15'e çıkarılabilir.
  static const _hedefKareSn = 10;

  /// Onay sesi: çalar bu süre sonra durdurulup havuza geri verilir (onay.wav ≈ 1,41 sn).
  static const _sesSuresi = Duration(milliseconds: 1500);

  static const _yesil = Color(0xFF3FBF7F);
  static const _turuncu = Color(0xFFF2B33D);
  static const _kirmizi = Color(0xFFFF5A72);

  CameraController? _kamera;
  List<CameraDescription> _kameralar = [];
  CameraDescription? _secili;
  bool _kameraIslemde = false;
  String? _hata;

  /// Zoom: 2× seçili mi ve kameranın desteklediği aralık. 2× uzaktaki yüze daha çok piksel düşürür
  /// (ön sıralar 1×, arka sıralar 2×). İşlem yükü değişmez, kare yine aynı çözünürlükte.
  bool _ikiKat = false;
  double _minZoom = 1, _maxZoom = 1;

  final AkisTespit _tespit = AkisTespit();
  FaceService? _yuz;
  /// Her seferinde güncel token'la (yoklama sırasında tekrar giriş yapılmış olabilir).
  ApiClient get _api => apiOf(context);
  final _kuyruk = YoklamaKuyrugu.instance;

  List<Ogrenci> _ogrenciler = [];
  Map<String, Ogrenci> _ogrenciMap = {};
  List<AdayVektor> _adaylar = [];
  String? _uyari;

  final IzTakipci _takipci = IzTakipci();

  /// Onay sesi (assets/sounds/onay.wav). Aynı anda birkaç öğrenci tanınabildiği için havuz.
  AudioPool? _ses;

  static const _oturumAdlari = ['Başta', 'Ortada', 'Sonda'];

  /// Seçili oturum (1…[oturumSayisi]) ve bugün her oturumdaki kişi sayısı.
  int _oturum = 1;
  Map<int, int> _oturumSayilari = {};

  /// Bugün bitirilen en son oturum (0 = hiçbiri).
  int _biten = 0;
  bool _bitiriliyor = false;

  /// Seçili oturumda VAR yazılmış öğrenciler. Oturum değişince yenisiyle değiştirilir.
  Set<String> _isaretlenen = {};
  int _sayi = 0; // bu ders için bugün en az bir oturumda VAR yazılan öğrenci sayısı
  Set<String> _bugunkuler = {};
  Timer? _gonderZamanlayici;

  /// Bir kare işlenirken gelen kareler atılır (gecikme birikmesin).
  bool _isleniyor = false;

  /// İşlenen kare hızı sınırı ([_hedefKareSn]).
  final _kareSiniri = ZamanSiniri(
    const Duration(microseconds: 1000000 ~/ _hedefKareSn),
    tolerans: const Duration(milliseconds: 10),
  );

  /// Aynı anda birkaç kişi tanınınca 300 ms içinde tek ses.
  final _sesSiniri = ZamanSiniri(const Duration(milliseconds: 300));
  List<KutuGorunum> _kutular = const [];
  Size? _goruntuBoyutu;

  // Teşhis
  Oy? _sonOy;
  double? _sonKeskinlik;

  /// Eşik ölçümü için teşhis kaydı (üç nokta menüsünden açılır; null = kapalı).
  TeshisKaydi? _teshis;
  int _kareSayaci = 0;
  DateTime _sayacBaslangic = DateTime.now();
  double _fps = 0;
  int _sonSureMs = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Dikey kilit: kare dönüşü sabit kalır, koordinat hesabı basitleşir.
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    WidgetsBinding.instance.addPostFrameCallback((_) => _baslat());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setPreferredOrientations(const []); // uygulamanın varsayılanına dön
    _gonderZamanlayici?.cancel();
    unawaited(_ses?.dispose());
    unawaited(_kameraKapat());
    unawaited(_tespit.kapat());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Akış modunda kamera arka planda açık kalırsa Android'de kilitlenebilir.
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      unawaited(_kameraKapat());
    } else if (state == AppLifecycleState.resumed && _kamera == null && _secili != null) {
      unawaited(_kameraAc(_secili!));
    }
  }

  Future<void> _baslat() async {
    // Öğrenciler ve bugünkü sayı: telefondaki veritabanından (kiosk ile aynı kaynak).
    try {
      final (adaylar, _) = await _kuyruk.kioskAdaylari(widget.ders.dersId);
      _ogrenciler = adaylar;
      _ogrenciMap = {for (final o in adaylar) o.ogrenciNo: o};
      _adaylar = AdayVektor.hazirla(adaylar, ogrenilen: await _kuyruk.ogrenilenler());
      _bugunkuler = {for (final k in await _kuyruk.kayitlar(dersId: widget.ders.dersId, gun: DateTime.now())) k.ogrenciNo};
      _sayi = _bugunkuler.length;
      // Bitirilmemiş ilk oturumdan başla (hepsi bittiyse sonuncu).
      _oturumSayilari = await _kuyruk.oturumSayilari(widget.ders.dersId, DateTime.now());
      _biten = await _kuyruk.bitenOturum(widget.ders.dersId, DateTime.now());
      _oturum = math.min(_biten + 1, oturumSayisi);
      _isaretlenen = await _kuyruk.oturumdakiler(widget.ders.dersId, DateTime.now(), _oturum);
      if (_ogrenciler.isEmpty) {
        _uyari = 'Telefonda öğrenci yok · Ayarlar → Senkronize et';
      } else if (_adaylar.isEmpty) {
        _uyari = 'Yüzü kayıtlı öğrenci yok · yalnızca listeden seçilebilir';
      }
    } catch (e) {
      _uyari = 'Öğrenciler okunamadı: $e';
    }
    unawaited(_sesYukle());
    try {
      _yuz = await FaceService.instance();
    } catch (_) {
      _uyari = 'Yüz modeli yüklenemedi · yalnızca listeden seçilebilir';
    }
    if (mounted) setState(() {});
    try {
      _kameralar = await availableCameras();
      if (_kameralar.isEmpty) throw 'Cihazda kamera bulunamadı';
      final arka = _kameralar.where((k) => k.lensDirection == CameraLensDirection.back);
      await _kameraAc(arka.isNotEmpty ? arka.first : _kameralar.first);
    } catch (e) {
      if (mounted) setState(() => _hata = 'Kamera açılamadı: $e');
    }
  }

  Future<void> _sesYukle() async {
    try {
      _ses = await AudioPool.create(
        source: AssetSource('sounds/onay.wav'),
        maxPlayers: 4,
        playerMode: PlayerMode.lowLatency,
        // Telefonda müzik vs. çalıyorsa onu durdurmasın, üstüne karışsın.
        audioContext: AudioContextConfig(focus: AudioContextConfigFocus.mixWithOthers).build(),
      );
    } catch (e) {
      debugPrint('Onay sesi yüklenemedi: $e');
    }
  }

  /// lowLatency modunda AudioPool "çalma bitti" olayını dinlemez: start()'ın döndürdüğü durdurma
  /// fonksiyonu çağrılmazsa çalar havuza dönmez, her tanımada yeni bir yerel çalar açılır ve hiç
  /// kapanmaz. Bu yüzden ses bitince durdurulur.
  void _sesCal() {
    if (!AppScope.read(context).onaySesi) return;
    final s = _ses;
    if (s == null || !_sesSiniri.izinVer(DateTime.now())) return;
    unawaited(s.start().then((durdur) {
      Timer(_sesSuresi, () => unawaited(durdur().then((_) {}, onError: (_) {})));
    }, onError: (_) {}));
  }

  // ---------------------------------------------------------------- kamera

  Future<void> _kameraAc(CameraDescription d) async {
    if (_kameraIslemde) return;
    _kameraIslemde = true;
    final cozunurluk = switch (AppScope.read(context).geziciCozunurluk) {
      GeziciCozunurluk.p720 => ResolutionPreset.high, // varsayılan
      GeziciCozunurluk.p1080 => ResolutionPreset.veryHigh,
    };
    try {
      await _kameraKapat();
      final k = CameraController(
        d,
        cozunurluk,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      await k.initialize();
      if (!mounted) {
        await k.dispose();
        return;
      }
      try {
        _minZoom = await k.getMinZoomLevel();
        _maxZoom = await k.getMaxZoomLevel();
        if (_ikiKat) await k.setZoomLevel(_zoomDegeri); // kamera yeniden açılınca seçili zoom korunur
      } catch (e) {
        _minZoom = _maxZoom = 1;
        debugPrint('Zoom ayarlanamadı: $e');
      }
      _secili = d;
      setState(() {
        _kamera = k;
        _kutular = const [];
        _hata = null;
      });
      await k.startImageStream((kare) => _kareGeldi(kare, d));
    } catch (e) {
      if (mounted) setState(() => _hata = 'Kamera açılamadı: $e');
    } finally {
      _kameraIslemde = false;
    }
  }

  Future<void> _kameraKapat() async {
    final k = _kamera;
    if (k == null) return;
    _kamera = null;
    if (mounted) setState(() => _kutular = const []);
    try {
      if (k.value.isStreamingImages) await k.stopImageStream();
    } catch (_) {}
    await k.dispose();
  }

  Future<void> _kameraDegistir() async {
    final simdiki = _secili;
    if (_kameralar.length < 2 || simdiki == null) return;
    final diger = _kameralar.firstWhere((k) => k.lensDirection != simdiki.lensDirection, orElse: () => simdiki);
    if (diger != simdiki) {
      _takipci.izler.clear();
      await _kameraAc(diger);
    }
  }

  /// Seçili zoom'un kameradaki gerçek değeri (2× desteklenmiyorsa en yüksek değer).
  double get _zoomDegeri => zoomSeviyesi(_ikiKat ? 2 : 1, _minZoom, _maxZoom);

  bool get _zoomVar => _maxZoom > _minZoom && _maxZoom > 1;

  String get _zoomYazisi {
    final z = _zoomDegeri;
    return z == z.roundToDouble() ? '${z.toInt()}×' : '${z.toStringAsFixed(1)}×';
  }

  Future<void> _zoomDegistir() async {
    final k = _kamera;
    if (k == null || _kameraIslemde) return;
    _ikiKat = !_ikiKat;
    // Kutuların konumu ve boyutu bir anda değişir: eski izler yeni yüzlere bağlanmasın.
    _takipci.izler.clear();
    setState(() => _kutular = const []);
    try {
      await k.setZoomLevel(_zoomDegeri);
    } catch (e) {
      debugPrint('Zoom ayarlanamadı: $e');
    }
  }

  Future<void> _cozunurlukSec(GeziciCozunurluk c) async {
    final a = AppScope.read(context);
    final d = _secili;
    if (a.geziciCozunurluk == c || d == null) return;
    a.geziciCozunurluk = c;
    _takipci.izler.clear();
    await _kameraAc(d);
  }

  // ---------------------------------------------------------------- kare işleme

  Future<void> _kareGeldi(CameraImage kare, CameraDescription d) async {
    if (_isleniyor || !mounted) return;
    if (!_kareSiniri.izinVer(DateTime.now())) return; // saniyede en fazla _hedefKareSn kare
    _isleniyor = true;
    final sw = Stopwatch()..start();
    try {
      final s = await _tespit.isle(kare, d);
      if (!mounted || s == null || _secili != d) return; // kamera bu arada değiştiyse eski sonucu at

      _takipci.guncelle([
        for (final f in s.yuzler) IzGirdisi(f.boundingBox, f.trackingId, f.headEulerAngleY ?? 0),
      ]);
      final yuz = _yuz;
      if (yuz != null && _adaylar.isNotEmpty) _tani(s.kare, yuz);
      _takipci.tekillestir();
      _yeniKesinleriIsaretle();

      _kareSayaci++;
      final gecen = DateTime.now().difference(_sayacBaslangic).inMilliseconds;
      if (gecen >= 1000) {
        _fps = _kareSayaci * 1000 / gecen;
        _kareSayaci = 0;
        _sayacBaslangic = DateTime.now();
      }
      setState(() {
        _goruntuBoyutu = s.goruntuBoyutu;
        _kutular = _gorunumler();
        _sonSureMs = sw.elapsedMilliseconds;
      });
    } catch (e) {
      debugPrint('Gezici kare hatası: $e');
    } finally {
      _isleniyor = false;
    }
  }

  /// Seçilen birkaç yüzü kırpıp modelden geçirir ve izlerine oy ekler.
  void _tani(KareVeri kare, FaceService yuz) {
    final ayar = KararAyari.esiktan(AppScope.read(context).esik);
    final secilen = _takipci.taranacaklar(
      enFazla: _karedeEnFazlaTanima,
      minGenislik: _minYuzGenisligi,
      maxYaw: _maxYaw,
    );
    if (secilen.isEmpty) return;
    final izler = <Iz>[];
    final girdiler = <Float32List>[];
    for (final iz in secilen) {
      final g = yuzGirdisi(kare, iz.hamKutu, yuz.girdiGenislik, yuz.girdiYukseklik);
      if (g == null) continue;
      // Bulanık kare oy vermez: model hiç çalışmaz (işlemci de rahatlar).
      final net = keskinlik(g, yuz.girdiGenislik, yuz.girdiYukseklik);
      _sonKeskinlik = net;
      if (net < minKeskinlik) {
        iz.bulanikKare(_takipci.kare, net);
        _teshis?.bulanik(iz, net);
        continue;
      }
      iz.sonKeskinlik = net;
      izler.add(iz);
      girdiler.add(g);
    }
    if (girdiler.isEmpty) return;
    final vektorler = yuz.vektorCikar(girdiler);
    for (var i = 0; i < izler.length; i++) {
      final iz = izler[i];
      final oy = oyVer(vektorler[i], _adaylar);
      final onceKilitli = iz.kilitli;
      iz.oyEkle(oy, ayar, _takipci.kare, vektor: vektorler[i]);
      _sonOy = oy;
      final t = _teshis;
      if (t != null) {
        t.oy(iz, oy, dogrulama: onceKilitli);
        if (!onceKilitli && iz.kilitli) t.olay('kesin', iz, iz.ogrenciNo);
        if (onceKilitli && !iz.kilitli) t.olay('kilit_acildi', iz, null);
      }
    }
  }

  void _teshisAcKapat() {
    setState(() => _teshis = _teshis == null ? TeshisKaydi() : null);
    bilgiGoster(context, _teshis == null ? 'Teşhis kaydı kapatıldı (kayıt silindi)' : 'Teşhis kaydı açık');
  }

  Future<void> _teshisPaylas() async {
    final t = _teshis;
    if (t == null || t.satirSayisi == 0) {
      bilgiGoster(context, 'Teşhis kaydı boş · önce menüden açıp biraz tara');
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final z = DateTime.now().toIso8601String().substring(0, 19).replaceAll(RegExp(r'[^0-9T]'), '');
      final kod = widget.ders.dersKodu.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '');
      final f = File('${dir.path}/teshis_${kod}_$z.csv');
      await f.writeAsString(t.csv, flush: true);
      await SharePlus.instance.share(ShareParams(
        files: [XFile(f.path, mimeType: 'text/csv')],
        subject: 'Pomegranate teşhis kaydı ${widget.ders.dersKodu}',
      ));
    } catch (e) {
      if (mounted) hataGoster(context, 'Teşhis kaydı paylaşılamadı: $e');
    }
  }

  void _yeniKesinleriIsaretle() {
    for (final iz in _takipci.canlilar) {
      final no = iz.ogrenciNo;
      if (!iz.kilitli || iz.cakisma || no == null || _isaretlenen.contains(no)) continue;
      final o = _ogrenciMap[no];
      if (o != null) unawaited(_isaretle(o));
    }
  }

  /// Öğrenciyi seçili oturuma yazar (telefona; oturum yoksa açılır) ve birkaç saniye içinde
  /// sunucuya göndermeyi dener. İnternet yoksa kayıt telefonda bekler.
  Future<void> _isaretle(Ogrenci o) async {
    final oturum = _oturum;
    final kume = _isaretlenen;
    if (!kume.add(o.ogrenciNo)) return;
    try {
      if (await _kuyruk.oturumaYaz(widget.ders, o, oturum) && mounted) {
        setState(() {
          _oturumSayilari[oturum] = (_oturumSayilari[oturum] ?? 0) + 1;
          if (_bugunkuler.add(o.ogrenciNo)) _sayi++;
        });
        unawaited(HapticFeedback.mediumImpact());
        _sesCal();
        _gonderZamanlayici ??= Timer(const Duration(seconds: 3), () {
          _gonderZamanlayici = null;
          unawaited(_kuyruk.gonder(_api).then((_) {}, onError: (_) {}));
        });
      }
    } catch (e) {
      kume.remove(o.ogrenciNo); // bir sonraki karede tekrar denensin
      debugPrint('Gezici yoklama yazılamadı: $e');
    }
  }

  /// Oturumu bitirir: kaydeder, sonraki oturuma geçer ve Excel'i paylaştırır.
  /// Son oturumda yoklama ekranı kapanır.
  Future<void> _oturumuBitir() async {
    if (_bitiriliyor) return;
    final biten = _oturum;
    final son = biten == oturumSayisi;
    final n = _oturumSayilari[biten] ?? 0;
    final tamam = await onayla(
      context,
      son ? 'Yoklamayı bitir' : '$biten. oturumu bitir',
      '$biten. oturumda $n kişi VAR yazıldı. Bitirince Excel dosyası oluşturulup nereye gönderileceği sorulacak'
      '${son ? '.' : ' ve ${biten + 1}. oturuma geçilecek.'}',
      evet: 'Bitir',
    );
    if (!tamam || !mounted) return;
    setState(() => _bitiriliyor = true);
    try {
      await _kuyruk.oturumuBitir(widget.ders.dersId, DateTime.now(), biten);
      _biten = math.max(_biten, biten);
      if (!son) await _oturumSec(biten + 1);
      if (!mounted) return;
      await oturumExceliniPaylas(context, widget.ders);
      if (son && mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _bitiriliyor = false);
    }
  }

  /// Oturum değişince tarama sıfırlanır; öğrenciler yeni oturum için yeniden tanınır.
  Future<void> _oturumSec(int o) async {
    if (o == _oturum) return;
    final kume = await _kuyruk.oturumdakiler(widget.ders.dersId, DateTime.now(), o);
    if (!mounted) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _oturum = o;
      _isaretlenen = kume;
      _takipci.izler.clear();
      _kutular = const [];
    });
  }

  List<KutuGorunum> _gorunumler() => [
        for (final iz in _takipci.canlilar) _gorunum(iz),
      ];

  KutuGorunum _gorunum(Iz iz) {
    final ad = iz.ogrenciNo == null ? null : _ogrenciMap[iz.ogrenciNo]?.adSoyad;
    return switch (iz.gorunen) {
      IzDurum.kesin => KutuGorunum(kutu: iz.kutu, renk: _yesil, etiket: ad ?? '✓'),
      IzDurum.tahmin => KutuGorunum(kutu: iz.kutu, renk: _turuncu, etiket: ad == null ? '?' : '$ad?'),
      IzDurum.bilinmiyor => KutuGorunum(kutu: iz.kutu, renk: _kirmizi, etiket: '?', yaziRengi: Colors.white),
      IzDurum.uzak => KutuGorunum(kutu: iz.kutu, renk: Colors.white54, etiket: 'yaklaş', kalin: false),
      IzDurum.taraniyor => KutuGorunum(kutu: iz.kutu, renk: Colors.white, kalin: false),
    };
  }

  // ---------------------------------------------------------------- dokunma / elle onay

  void _dokunuldu(Offset p, Size alan) {
    final g = _goruntuBoyutu;
    final k = _kamera;
    if (g == null || k == null) return;
    final aynali = k.description.lensDirection == CameraLensDirection.front;
    Iz? hedef;
    for (final iz in _takipci.canlilar) {
      if (ekranaCevir(iz.kutu, g, alan, aynali: aynali).inflate(16).contains(p)) {
        hedef = iz;
        break;
      }
    }
    if (hedef == null) return;
    if (hedef.gorunen == IzDurum.kesin) {
      final ad = _ogrenciMap[hedef.ogrenciNo]?.adSoyad ?? '';
      bilgiGoster(context, '$ad · Oturum $_oturum · VAR');
      return;
    }
    // Dokunulan anın vektörü: onay penceresi açıkken tarama sürer, iz bu arada başka yüze geçebilir
    // ya da yüz değişebilir. Öğrenilecek vektör hocanın gördüğü yüzden olmalı.
    unawaited(_onaySor(hedef, hedef.sonVektor));
  }

  /// [vektor]: dokunulduğu andaki son (kalite kontrolünden geçmiş) vektör; onaylanırsa öğrenilir.
  Future<void> _onaySor(Iz iz, List<double>? vektor) async {
    final aday = (iz.cakisma || iz.ogrenciNo == null) ? null : _ogrenciMap[iz.ogrenciNo];
    final secim = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => _OnaySayfasi(aday: aday),
    );
    if (!mounted || secim == null) return;
    Ogrenci? o;
    if (secim == 'evet') {
      o = aday;
    } else if (secim == 'liste') {
      o = await ogrenciSec(context, _ogrenciler);
    }
    if (o == null || !mounted) return;
    // Öğren: bu yüzün canlı görüntü vektörü artık bu öğrenciye ait sayılır (yalnızca telefonda).
    final v = vektor;
    if (v != null) {
      unawaited(_kuyruk.ogrenilenEkle(o.ogrenciNo, v).then((_) {}, onError: (_) {}));
      final i = _adaylar.indexWhere((a) => a.ogrenci.ogrenciNo == o!.ogrenciNo);
      if (i >= 0) {
        _adaylar[i].vektorler.add(v);
      } else {
        _adaylar.add(AdayVektor(o, [v]));
      }
    }
    iz.elleOnayla(o.ogrenciNo);
    _teshis?.olay('elle', iz, o.ogrenciNo);
    _takipci.tekillestir();
    await _isaretle(o);
    if (mounted) setState(() => _kutular = _gorunumler());
  }

  Future<void> _listedenSec() async {
    final o = await ogrenciSec(context, _ogrenciler);
    if (o != null && mounted) await _isaretle(o);
  }

  // ---------------------------------------------------------------- arayüz

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final k = _kamera;
    final ust = MediaQuery.paddingOf(context).top;
    final alt = MediaQuery.paddingOf(context).bottom;
    final g = _goruntuBoyutu;
    final canli = _takipci.canlilar.toList();
    final bekleyen = canli.where((i) => i.gorunen == IzDurum.tahmin).length;

    return Scaffold(
      backgroundColor: c.cameraBg,
      body: Stack(children: [
        // Kamera + kutular: ikisi AYNI alanı kaplar, painter'ın boyutu önizlemeyle aynıdır.
        Positioned.fill(
          child: k != null && k.value.isInitialized
              ? LayoutBuilder(
                  builder: (_, kisit) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (d) => _dokunuldu(d.localPosition, kisit.biggest),
                    child: Stack(fit: StackFit.expand, children: [
                      ClipRect(
                        child: FittedBox(
                          fit: BoxFit.cover,
                          child: SizedBox(width: 100, height: 100 * k.value.aspectRatio, child: CameraPreview(k)),
                        ),
                      ),
                      if (g != null)
                        CustomPaint(
                          painter: YuzKutulariPainter(
                            kutular: _kutular,
                            goruntuBoyutu: g,
                            aynali: k.description.lensDirection == CameraLensDirection.front,
                          ),
                        ),
                    ]),
                  ),
                )
              : Center(
                  child: _hata != null
                      ? Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(_hata!,
                              textAlign: TextAlign.center, style: const TextStyle(color: NarColors.acikPembe)),
                        )
                      : Icon(Icons.groups_outlined, size: 120, color: c.cameraShape),
                ),
        ),
        // Üst bar
        Positioned(
          left: 16,
          right: 16,
          top: ust + 16,
          child: Row(children: [
            _YuvarlakButon(icon: Icons.close, etiket: 'Yoklamayı kapat', onTap: () => Navigator.pop(context)),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(color: const Color(0x99140408), borderRadius: BorderRadius.circular(14)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${widget.ders.dersKodu} · YOKLAMA', style: NarText.mono(11, color: NarColors.pembe)),
                  Text(widget.ders.dersAdi,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: NarColors.acikPembe, fontSize: 14, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
            const SizedBox(width: 10),
            _YuvarlakButon(
              icon: AppScope.of(context).onaySesi ? Icons.volume_up_outlined : Icons.volume_off_outlined,
              etiket: AppScope.of(context).onaySesi ? 'Onay sesini kapat' : 'Onay sesini aç',
              onTap: () {
                final a = AppScope.read(context);
                a.onaySesi = !a.onaySesi;
              },
            ),
            if (_zoomVar) ...[
              const SizedBox(width: 10),
              _YuvarlakButon(
                yazi: _zoomYazisi,
                etiket: _ikiKat ? 'Yakınlaştırmayı kapat' : 'Yakınlaştır (arka sıralar)',
                onTap: _zoomDegistir,
              ),
            ],
            if (_kameralar.length > 1) ...[
              const SizedBox(width: 10),
              _YuvarlakButon(icon: Icons.cameraswitch_outlined, etiket: 'Kamerayı değiştir', onTap: _kameraDegistir),
            ],
            const SizedBox(width: 10),
            _DigerMenu(
              cozunurluk: AppScope.of(context).geziciCozunurluk,
              onCozunurluk: _cozunurlukSec,
              teshisAcik: _teshis != null,
              teshisSatir: _teshis?.satirSayisi ?? 0,
              onTeshisAcKapat: _teshisAcKapat,
              onTeshisPaylas: _teshisPaylas,
            ),
          ]),
        ),
        // Oturum seçici
        Positioned(
          left: 16,
          right: 16,
          top: ust + 16 + 44 + 10,
          child: Row(children: [
            for (var o = 1; o <= oturumSayisi; o++) ...[
              if (o > 1) const SizedBox(width: 8),
              Expanded(
                  child: _OturumDugmesi(
                numara: o,
                ad: _oturumAdlari[o - 1],
                sayi: _oturumSayilari[o] ?? 0,
                secili: o == _oturum,
                onTap: () => _oturumSec(o),
              )),
            ],
          ]),
        ),
        // Alt şerit: sayılar + listeden seç + teşhis
        Positioned(
          left: 16,
          right: 16,
          bottom: alt + 16,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              decoration: BoxDecoration(color: const Color(0xCC140408), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Expanded(
                  child:
                      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Semantics(
                      liveRegion: true,
                      child: Text('${_oturumSayilari[_oturum] ?? 0} kişi · Oturum $_oturum',
                          style: NarText.display(22, color: NarColors.acikPembe)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _uyari ??
                          (bekleyen > 0
                              ? 'kadrajda ${canli.length} · $bekleyen onay bekliyor (turuncuya dokun)'
                              : 'kadrajda ${canli.length} yüz'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: _uyari != null ? _turuncu : NarColors.gulKurusu),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'bugün $_sayi var · ${_fps.toStringAsFixed(1)} kare/sn · $_sonSureMs ms'
                    '${_sonOy == null ? '' : ' · skor ${_sonOy!.skor.toStringAsFixed(2)} fark ${_sonOy!.fark.toStringAsFixed(2)}'}'
                    '${_sonKeskinlik == null ? '' : ' · net ${_sonKeskinlik!.toStringAsFixed(2)}'}'
                    '${_teshis == null ? '' : ' · kayıt ${_teshis!.satirSayisi}'}',
                      style: NarText.mono(10, color: NarColors.gulKurusu.withValues(alpha: 0.7)),
                    ),
                  ]),
                ),
                const SizedBox(width: 8),
                Material(
                  color: const Color(0x33FFFFFF),
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _ogrenciler.isEmpty ? null : _listedenSec,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.person_search_outlined, color: NarColors.acikPembe, size: 22),
                        SizedBox(height: 2),
                        Text('Listeden', style: TextStyle(color: NarColors.acikPembe, fontSize: 11)),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: NarColors.parlakNar,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _bitiriliyor ? null : _oturumuBitir,
                icon: Icon(_oturum == oturumSayisi ? Icons.flag_outlined : Icons.check_circle_outline,
                    color: Colors.white),
                label: Text(
                  _oturum == oturumSayisi ? 'Yoklamayı bitir' : '$_oturum. oturumu bitir',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _OturumDugmesi extends StatelessWidget {
  const _OturumDugmesi(
      {required this.numara, required this.ad, required this.sayi, required this.secili, required this.onTap});

  final int numara;
  final String ad;
  final int sayi;
  final bool secili;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: secili,
        label: 'Oturum $numara, $ad, $sayi kişi',
        child: Material(
          color: secili ? NarColors.parlakNar : const Color(0x99140408),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Oturum $numara', style: NarText.mono(10, color: secili ? Colors.white : NarColors.gulKurusu)),
                    Text(ad,
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: secili ? Colors.white : NarColors.acikPembe)),
                  ]),
                ),
                Text('$sayi', style: NarText.display(18, color: secili ? Colors.white : NarColors.acikPembe)),
              ]),
            ),
          ),
        ),
      );
}

/// Turuncu/kırmızı kutuya dokununca açılan onay sayfası. 'evet' / 'liste' / null döner.
class _OnaySayfasi extends StatelessWidget {
  const _OnaySayfasi({required this.aday});

  final Ogrenci? aday;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final a = aday;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(a == null ? 'Bu kim?' : '${a.adSoyad} mı?', style: NarText.display(24, color: c.text)),
          const SizedBox(height: 4),
          Text(
            a == null
                ? 'Tanınamadı. Listeden seçerek VAR yazabilirsin.'
                : '${a.ogrenciNo} · emin olunamadı, onaylarsan VAR yazılır.',
            style: TextStyle(fontSize: 14, color: c.muted),
          ),
          const SizedBox(height: 16),
          if (a != null) ...[
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: () => Navigator.pop(context, 'evet'),
              child: const Text('Evet, VAR yaz', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: () => Navigator.pop(context, 'liste'),
            child: Text(a == null ? 'Listeden seç' : 'Başkası · listeden seç', style: const TextStyle(fontSize: 15)),
          ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
        ]),
      ),
    );
  }
}

class _YuvarlakButon extends StatelessWidget {
  const _YuvarlakButon({this.icon, this.yazi, required this.etiket, required this.onTap})
      : assert(icon != null || yazi != null);

  final IconData? icon;

  /// İkon yerine kısa yazı (ör. zoom için "2×").
  final String? yazi;
  final String etiket;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: etiket,
        child: Material(
          color: const Color(0x99140408),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: yazi != null
                    ? Text(yazi!,
                        style: const TextStyle(color: NarColors.acikPembe, fontSize: 15, fontWeight: FontWeight.w700))
                    : Icon(icon, color: NarColors.acikPembe, size: 22),
              ),
            ),
          ),
        ),
      );
}

/// Üst bardaki üç nokta menüsü: kamera çözünürlüğü (720p / 1080p) ve teşhis kaydı.
class _DigerMenu extends StatelessWidget {
  const _DigerMenu({
    required this.cozunurluk,
    required this.onCozunurluk,
    required this.teshisAcik,
    required this.teshisSatir,
    required this.onTeshisAcKapat,
    required this.onTeshisPaylas,
  });

  final GeziciCozunurluk cozunurluk;
  final ValueChanged<GeziciCozunurluk> onCozunurluk;
  final bool teshisAcik;
  final int teshisSatir;
  final VoidCallback onTeshisAcKapat, onTeshisPaylas;

  static const _teshisAcKapat = 'teshis', _teshisPaylas = 'paylas';

  @override
  Widget build(BuildContext context) => PopupMenuButton<Object>(
        tooltip: 'Diğer ayarlar',
        onSelected: (v) => switch (v) {
          GeziciCozunurluk c => onCozunurluk(c),
          _teshisAcKapat => onTeshisAcKapat(),
          _teshisPaylas => onTeshisPaylas(),
          _ => null,
        },
        itemBuilder: (_) => [
          const PopupMenuItem<Object>(enabled: false, child: Text('Kamera çözünürlüğü')),
          for (final c in GeziciCozunurluk.values)
            CheckedPopupMenuItem<Object>(
              value: c,
              checked: c == cozunurluk,
              child: Text(c == GeziciCozunurluk.p720 ? '${c.ad} (varsayılan)' : '${c.ad} (uzak, daha çok ısınır)'),
            ),
          const PopupMenuDivider(),
          CheckedPopupMenuItem<Object>(
            value: _teshisAcKapat,
            checked: teshisAcik,
            child: const Text('Teşhis kaydı (eşik ölçümü)'),
          ),
          PopupMenuItem<Object>(
            value: _teshisPaylas,
            enabled: teshisAcik && teshisSatir > 0,
            child: Text('Teşhis kaydını paylaş ($teshisSatir satır)'),
          ),
        ],
        child: Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(color: Color(0x99140408), shape: BoxShape.circle),
          child: const Icon(Icons.more_vert, color: NarColors.acikPembe, size: 22),
        ),
      );
}
