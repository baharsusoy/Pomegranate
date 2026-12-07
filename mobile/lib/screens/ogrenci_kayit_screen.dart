import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../face/akis_tespit.dart';
import '../face/face_service.dart';
import '../face/gezici_tanima.dart';
import '../face/yuz_girdisi.dart';
import '../face/zaman_siniri.dart';
import '../kuyruk.dart';
import '../models/models.dart';
import '../settings.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';

/// 5 · Öğrenci kaydı / yüz tanıtma.
/// Canlı kamera akışından (fotoğraf diske yazılmadan) art arda [_hedefKare] net ve tutarlı kare alır.
class OgrenciKayitScreen extends StatefulWidget {
  const OgrenciKayitScreen({super.key, this.mevcut});

  final Ogrenci? mevcut;

  @override
  State<OgrenciKayitScreen> createState() => _OgrenciKayitScreenState();
}

class _OgrenciKayitScreenState extends State<OgrenciKayitScreen> with WidgetsBindingObserver {
  static const _maksYaw = 15.0;
  static const _maksRoll = 20.0;
  static const _maksKaymaX = 0.20;
  static const _maksKaymaY = 0.24;
  static const _minGenislik = 0.20;
  static const _hedefKare = 5;
  static const _kareArasi = Duration(milliseconds: 300);

  /// İki göz olasılığının ortalaması; gözlük yansımasında tek göz düşse bile kayıt kilitlenmez.
  static const _minGozAcik = 0.30;

  late final TextEditingController _ad = TextEditingController(text: widget.mevcut?.adSoyad ?? '');
  late final TextEditingController _no = TextEditingController(text: widget.mevcut?.ogrenciNo ?? '');
  bool _riza = false;

  CameraController? _kamera;
  List<CameraDescription> _kameralar = [];
  CameraDescription? _secili;
  final AkisTespit _tespit = AkisTespit.kayit();
  FaceService? _yuz;
  String? _kameraHata;

  final List<List<double>> _vektorler = [];
  final _kareSiniri = ZamanSiniri(const Duration(milliseconds: 180));
  DateTime? _sonKabul;
  bool _isleniyor = false;
  bool _kameraIslemde = false;
  String _ipucu = 'Kamera hazırlanıyor';
  bool _kaydediyor = false;
  String? _uyari;

  bool get _tamam => _vektorler.length >= _hedefKare;
  bool get _guncelleme => widget.mevcut != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _hazirla();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SystemChrome.setPreferredOrientations(const []);
    unawaited(_kameraKapat());
    unawaited(_tespit.kapat());
    _ad.dispose();
    _no.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive || state == AppLifecycleState.paused) {
      unawaited(_kameraKapat());
    } else if (state == AppLifecycleState.resumed && _kamera == null && _secili != null) {
      unawaited(_kameraAc(_secili!));
    }
  }

  Future<void> _hazirla() async {
    try {
      _yuz = await FaceService.instance();
    } catch (_) {
      if (mounted) setState(() => _kameraHata = 'Yüz modeli yüklenemedi (assets/models/mobilefacenet.tflite).');
      return;
    }
    try {
      _kameralar = await availableCameras();
      if (_kameralar.isEmpty) throw 'Cihazda kamera bulunamadı';
      final arka = _kameralar.where((k) => k.lensDirection == CameraLensDirection.back);
      await _kameraAc(arka.isNotEmpty ? arka.first : _kameralar.first);
    } catch (e) {
      if (mounted) setState(() => _kameraHata = 'Kamera açılamadı: $e');
    }
  }

  Future<void> _kameraAc(CameraDescription d) async {
    if (_kameraIslemde) return;
    _kameraIslemde = true;
    try {
      await _kameraKapat();
      final k = CameraController(
        d,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      await k.initialize();
      if (!mounted) {
        await k.dispose();
        return;
      }
      _secili = d;
      _kareSiniri.sifirla();
      setState(() {
        _kamera = k;
        _kameraHata = null;
        if (!_tamam) _ipucu = 'Yüzü çerçeveye getir';
      });
      await k.startImageStream((kare) => _kareGeldi(kare, d));
    } catch (e) {
      if (mounted) setState(() => _kameraHata = 'Kamera açılamadı: $e');
    } finally {
      _kameraIslemde = false;
    }
  }

  Future<void> _kameraKapat() async {
    final k = _kamera;
    if (k == null) return;
    _kamera = null;
    try {
      if (k.value.isStreamingImages) await k.stopImageStream();
    } catch (_) {}
    await k.dispose();
  }

  Future<void> _kameraDegistir() async {
    final s = _secili;
    if (_kameralar.length < 2 || s == null) return;
    final diger = _kameralar.firstWhere((x) => x.lensDirection != s.lensDirection, orElse: () => s);
    if (diger != s) await _kameraAc(diger);
  }

  void _ipucuYaz(String m) {
    if (mounted && _ipucu != m) setState(() => _ipucu = m);
  }

  Future<void> _kareGeldi(CameraImage kare, CameraDescription d) async {
    if (_isleniyor || _tamam || _kameraIslemde || !mounted) return;
    final yuz = _yuz;
    if (yuz == null) return;
    final simdi = DateTime.now();
    if (!_kareSiniri.izinVer(simdi)) return;
    _isleniyor = true;
    try {
      final s = await _tespit.isle(kare, d);
      if (!mounted || s == null || _secili != d || _tamam) return;
      if (s.yuzler.isEmpty) {
        _ipucuYaz('Yüzü çerçeveye getir');
        return;
      }
      final yuzler = List.of(s.yuzler)
        ..sort((a, b) => (b.boundingBox.width * b.boundingBox.height).compareTo(a.boundingBox.width * a.boundingBox.height));
      final f = yuzler.first;
      final r = f.boundingBox;
      final gw = s.goruntuBoyutu.width, gh = s.goruntuBoyutu.height;
      final genislik = r.width / gw;
      final merkezX = r.center.dx / gw;
      final merkezY = r.center.dy / gh;
      final yaw = f.headEulerAngleY ?? 0;
      final roll = yuzRollDerece(f);
      final gozAcik = gozAcikligiDegerlendir(f.leftEyeOpenProbability, f.rightEyeOpenProbability);

      // Konum, açı ve göz kontrolü modelden önce yapılır; reddedilen karede TFLite çalışmaz.
      final String? sorun;
      if (genislik < _minGenislik) {
        sorun = 'Biraz yaklaş';
      } else if ((merkezX - 0.5).abs() > _maksKaymaX || (merkezY - 0.5).abs() > _maksKaymaY) {
        sorun = 'Yüzü çerçevenin ortasına getir';
      } else if (yaw.abs() > _maksYaw) {
        sorun = 'Kameraya düz bakmalı';
      } else if (roll.abs() > _maksRoll) {
        sorun = 'Başını dik tut';
      } else if (gozAcik != null && gozAcik < _minGozAcik) {
        sorun = 'Gözler açık olmalı';
      } else {
        sorun = null;
      }
      if (sorun != null) {
        _ipucuYaz(sorun);
        return;
      }

      if (_sonKabul != null && simdi.difference(_sonKabul!) < _kareArasi) return;

      final g = yuzGirdisi(s.kare, r, yuz.girdiGenislik, yuz.girdiYukseklik, rollDerece: roll);
      if (g == null) {
        _ipucuYaz('Yüzü çerçeveye getir');
        return;
      }
      final net = keskinlik(g, yuz.girdiGenislik, yuz.girdiYukseklik);
      if (net < minKeskinlik) {
        _ipucuYaz('Sabit tut, görüntü bulanık');
        return;
      }

      final emb = yuz.vektorCikarTek(g);
      if (!kayitVektorTutarliMi(emb, _vektorler)) {
        _ipucuYaz('Yüz net okunamadı, sabit kal');
        return;
      }

      _sonKabul = simdi;
      setState(() {
        _vektorler.add(emb);
        _uyari = null;
      });
      if (!_tamam) {
        _ipucuYaz('Hafifçe başını oynat… ${_vektorler.length}/$_hedefKare');
      }
    } catch (_) {
      // Kamera geçişinde gelen geçici akış hatasını yoksay.
    } finally {
      _isleniyor = false;
    }
  }

  void _tekrar() {
    if (_vektorler.isEmpty) return;
    _sonKabul = null;
    setState(() {
      _vektorler.clear();
      _uyari = null;
      _ipucu = 'Yüzü çerçeveye getir';
    });
  }

  /// Bu yüz başka bir öğrenci olarak zaten kayıtlıysa sorar. Devam edilecekse true.
  Future<bool> _ayniYuzKontrol(String no) async {
    final hepsi = await YoklamaKuyrugu.instance.ogrenciler();
    if (!mounted) return false;
    final esik = AppScope.read(context).esik;
    final adaylar = AdayVektor.hazirla([for (final o in hepsi) if (o.ogrenciNo != no) o]);
    if (adaylar.isEmpty) return true;
    final map = {for (final a in adaylar) a.ogrenci.ogrenciNo: a.ogrenci};
    (Ogrenci, double)? enIyi;
    for (final v in _vektorler) {
      final oy = oyVer(v, adaylar);
      final o = oy.ogrenciNo == null ? null : map[oy.ogrenciNo];
      if (o != null && (enIyi == null || oy.skor > enIyi.$2)) enIyi = (o, oy.skor);
    }
    if (enIyi == null || enIyi.$2 < esik) return true;
    final (o, skor) = enIyi;
    return onayla(
      context,
      'Bu yüz zaten kayıtlı olabilir',
      'Çekilen yüz, ${o.adSoyad} (${o.ogrenciNo}) ile %${(skor * 100).round()} benziyor. '
          'Aynı kişiyi iki numarayla kaydetmek yoklamada karışıklık yaratır.\n\nYine de kaydedilsin mi?',
      evet: 'Yine de kaydet',
    );
  }

  Future<void> _kaydet() async {
    final ad = _ad.text.trim(), no = _no.text.trim();
    if (ad.isEmpty || no.isEmpty) {
      setState(() => _uyari = 'Ad soyad ve öğrenci no gerekli.');
      return;
    }
    if (!_riza) {
      setState(() => _uyari = 'Devam etmek için açık rıza kutusunu işaretle.');
      return;
    }
    setState(() => _kaydediyor = true);
    if (!await _ayniYuzKontrol(no)) {
      if (mounted) setState(() => _kaydediyor = false);
      return;
    }
    if (!mounted) return;
    final yuz = YuzVektoru(aykiriVektorleriEle(List.of(_vektorler)));
    try {
      final api = apiOf(context);
      final kaydedilen = _guncelleme
          ? await api.ogrenciGuncelle(widget.mevcut!.ogrenciNo, yuz: yuz)
          : await api.ogrenciKaydet(no, ad, yuz);
      await YoklamaKuyrugu.instance.ogrenciKaydedildi(kaydedilen);
      if (!mounted) return;
      bilgiGoster(context, _guncelleme ? 'Yüz verisi güncellendi: $ad' : 'Sisteme kaydedildi: $ad');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _uyari = e.toString());
    } finally {
      if (mounted) setState(() => _kaydediyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final k = _kamera;
    final altBosluk = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: Column(children: [
        NarHeader(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
          children: [
            Row(children: [
              IconButton(
                tooltip: 'Geri',
                onPressed: () => Navigator.maybePop(context),
                icon: Icon(Icons.chevron_left, size: 28, color: c.headerText),
              ),
              Expanded(child: Text(_guncelleme ? 'Yeniden tanıt' : 'Yeni öğrenci', style: NarText.display(22, color: c.headerText))),
              if (_kameralar.length > 1)
                IconButton(
                  tooltip: 'Kamerayı değiştir',
                  onPressed: _kameraDegistir,
                  icon: Icon(Icons.cameraswitch_outlined, color: c.headerMuted),
                ),
            ]),
          ],
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 18, 20, 12), children: [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _ad,
                  enabled: !_guncelleme,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Ad soyad'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _no,
                  enabled: !_guncelleme,
                  keyboardType: TextInputType.number,
                  style: NarText.mono(16, color: c.text),
                  decoration: const InputDecoration(labelText: 'Öğrenci no'),
                ),
              ),
            ]),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Container(
                height: 340,
                color: NarColors.bordo,
                child: Stack(children: [
                  if (k != null && k.value.isInitialized)
                    Positioned.fill(
                      child: FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(width: 100, height: 100 * k.value.aspectRatio, child: CameraPreview(k)),
                      ),
                    )
                  else
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: _kameraHata != null
                            ? Text(_kameraHata!, textAlign: TextAlign.center, style: const TextStyle(color: NarColors.gulKurusu))
                            : const CircularProgressIndicator(color: NarColors.pembe),
                      ),
                    ),
                  Center(
                    child: Container(
                      width: 190,
                      height: 240,
                      decoration: BoxDecoration(
                        border: Border.all(color: _tamam ? const Color(0xFF5FD39B) : NarColors.pembe, width: 4),
                        borderRadius: const BorderRadius.all(Radius.elliptical(95, 120)),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    top: 16,
                    right: 16,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(color: const Color(0xB3140408), borderRadius: BorderRadius.circular(12)),
                        child: Text(
                          _tamam ? '✓ $_hedefKare kare alındı, kaydedebilirsin' : _ipucu,
                          style: const TextStyle(color: NarColors.acikPembe, fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
            if (_uyari != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: c.errBg, borderRadius: BorderRadius.circular(12)),
                child: Text(_uyari!, style: TextStyle(color: c.err, fontSize: 14)),
              ),
            ],
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Checkbox(value: _riza, onChanged: (v) => setState(() => _riza = v ?? false)),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _riza = !_riza),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      'Öğrenci, yüz verisinin yalnızca yoklama için vektör olarak saklanmasına açık rıza verdi.',
                      style: TextStyle(fontSize: 13, height: 1.4, color: c.muted),
                    ),
                  ),
                ),
              ),
            ]),
          ]),
        ),
        Container(
          color: NarColors.bordo,
          padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + altBosluk),
          child: Row(children: [
            SizedBox(
              height: 54,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFF5A2A37)),
                  foregroundColor: NarColors.acikPembe,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                onPressed: _vektorler.isNotEmpty && !_kaydediyor ? _tekrar : null,
                child: const Text('Tekrar', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 54,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: NarColors.parlakNar,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _tamam && !_kaydediyor ? _kaydet : null,
                  icon: Icon(_tamam ? Icons.check : Icons.face_retouching_natural),
                  label: Text(
                    _kaydediyor
                        ? 'Kaydediliyor…'
                        : _tamam
                            ? 'Kaydet'
                            : _vektorler.isEmpty
                                ? 'Yüz bekleniyor…'
                                : 'Yüz alınıyor… ${_vektorler.length}/$_hedefKare',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}
