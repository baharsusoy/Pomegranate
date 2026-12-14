import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../face/face_service.dart';
import '../kuyruk.dart';
import '../models/models.dart';
import '../settings.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';

/// 5 · Öğrenci kaydı / yüz tanıtma.
///  * Yeni öğrenci → POST /students/enroll
///  * [mevcut] verilirse "Yeniden tanıt" → PUT /students/{no} (yalnızca yüz verisi)
/// Arka kamera açılır; yüz çerçeveye oturup düz baktığı sürece art arda [_hedefKare]
/// kare otomatik alınır, her biri vektöre çevrilir, fotoğraf saklanmaz.
/// Birden fazla kare, tek karede ışık/göz kırpma kaynaklı kötü bir vektör riskini azaltır.
/// Kaydetmeden önce yüz, kayıtlı tüm öğrencilerle karşılaştırılır (aynı yüz iki kez kaydolmasın).
class OgrenciKayitScreen extends StatefulWidget {
  const OgrenciKayitScreen({super.key, this.mevcut});

  final Ogrenci? mevcut;

  @override
  State<OgrenciKayitScreen> createState() => _OgrenciKayitScreenState();
}

class _OgrenciKayitScreenState extends State<OgrenciKayitScreen> {
  // "Çerçeveye oturdu" sayılması için sınırlar (fotoğrafa oranla).
  static const _maksYaw = 15.0; // derece; ±15°'lik doğal kafa hareketi kabul (daha fazlası "düz bakmıyor")
  static const _maksKaymaX = 0.18; // yüz merkezi ortadan en fazla bu kadar sapabilir
  static const _maksKaymaY = 0.22;
  static const _minGenislik = 0.22; // yüz, fotoğraf genişliğinin en az bu kadarı olmalı
  static const _hedefKare = 5; // kaydedilecek kare sayısı (yalnızca yeni kayıtlar; eskiler aynen çalışır)

  /// Kabul edilen iki kare arasında en az bu kadar beklenir: kareler birbirinin aynısı olmasın,
  /// arada kafa biraz oynasın.
  static const _kareArasi = Duration(milliseconds: 350);
  static const _minGozAcik = 0.4; // gözler kapalı/yarı kapalı kareler alınmasın

  late final TextEditingController _ad = TextEditingController(text: widget.mevcut?.adSoyad ?? '');
  late final TextEditingController _no = TextEditingController(text: widget.mevcut?.ogrenciNo ?? '');
  bool _riza = false;

  CameraController? _kamera;
  List<CameraDescription> _kameralar = [];
  FaceService? _yuz;
  String? _kameraHata;

  final List<List<double>> _vektorler = [];
  bool _donguAcik = false;
  bool _mesgul = false; // kamera değiştirilirken
  String _ipucu = 'Kamera hazırlanıyor';
  bool _kaydediyor = false;
  String? _uyari;

  bool get _tamam => _vektorler.length >= _hedefKare;
  bool get _guncelleme => widget.mevcut != null;

  @override
  void initState() {
    super.initState();
    _hazirla();
  }

  @override
  void dispose() {
    _donguAcik = false;
    _kamera?.dispose();
    _ad.dispose();
    _no.dispose();
    super.dispose();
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
      final arka = _kameralar.where((k) => k.lensDirection == CameraLensDirection.back);
      await _kameraAc(arka.isNotEmpty ? arka.first : _kameralar.first);
    } catch (e) {
      if (mounted) setState(() => _kameraHata = 'Kamera açılamadı: $e');
      return;
    }
    unawaited(_otomatikCek());
  }

  Future<void> _kameraAc(CameraDescription d) async {
    final eski = _kamera;
    final k = CameraController(d, ResolutionPreset.medium, enableAudio: false);
    await k.initialize();
    if (!mounted) {
      await k.dispose();
      return;
    }
    setState(() => _kamera = k);
    await eski?.dispose();
  }

  Future<void> _kameraDegistir() async {
    final s = _kamera?.description;
    if (s == null) return;
    _mesgul = true;
    try {
      await _kameraAc(_kameralar.firstWhere((x) => x.lensDirection != s.lensDirection, orElse: () => s));
    } finally {
      _mesgul = false;
    }
  }

  void _ipucuYaz(String m) {
    if (mounted && _ipucu != m) setState(() => _ipucu = m);
  }

  /// Yüz çerçeveye oturup düz baktığı ilk karede vektörü alır; düğme yok.
  Future<void> _otomatikCek() async {
    if (_donguAcik) return;
    _donguAcik = true;
    _ipucuYaz('Yüzü çerçeveye getir');
    while (mounted && _donguAcik && !_tamam) {
      final k = _kamera;
      if (k == null || _yuz == null || !k.value.isInitialized || _mesgul || k.value.isTakingPicture) {
        await Future.delayed(const Duration(milliseconds: 300));
        continue;
      }
      try {
        final foto = await k.takePicture();
        final YuzOkuma okuma;
        try {
          okuma = await _yuz!.oku(foto.path);
        } finally {
          unawaited(File(foto.path).delete().then((_) {}, onError: (_) {})); // fotoğraf hiçbir durumda kalmaz
        }
        if (!mounted || !_donguAcik) break;

        final String? sorun;
        if (okuma.genislik < _minGenislik) {
          sorun = 'Biraz yaklaş';
        } else if ((okuma.merkezX - 0.5).abs() > _maksKaymaX || (okuma.merkezY - 0.5).abs() > _maksKaymaY) {
          sorun = 'Yüzü çerçevenin ortasına getir';
        } else if (okuma.yaw.abs() > _maksYaw) {
          sorun = 'Kameraya düz bakmalı';
        } else if (okuma.gozAcik != null && okuma.gozAcik! < _minGozAcik) {
          sorun = 'Gözler açık olmalı';
        } else {
          sorun = null;
        }
        if (sorun != null) {
          _ipucuYaz(sorun);
          await Future.delayed(const Duration(milliseconds: 150));
          continue;
        }
        setState(() {
          _vektorler.add(okuma.embedding);
          _uyari = null;
        });
        if (!_tamam) {
          _ipucuYaz('Hafifçe başını oynat… ${_vektorler.length}/$_hedefKare');
          await Future.delayed(_kareArasi);
        }
      } on YuzBulunamadi {
        _ipucuYaz('Yüzü çerçeveye getir');
        await Future.delayed(const Duration(milliseconds: 250));
      } catch (_) {
        // Kamera değişirken vb. geçici hatalar: sessizce tekrar dene
        await Future.delayed(const Duration(milliseconds: 500));
      }
    }
    _donguAcik = false;
  }

  void _tekrar() {
    if (_vektorler.isEmpty) return;
    setState(() {
      _vektorler.clear();
      _uyari = null;
    });
    unawaited(_otomatikCek());
  }

  /// Bu yüz başka bir öğrenci olarak zaten kayıtlıysa sorar. Devam edilecekse true.
  Future<bool> _ayniYuzKontrol(String no) async {
    // Telefondaki öğrencilerle karşılaştırılır (sunucu beklenmez).
    final hepsi = await YoklamaKuyrugu.instance.ogrenciler();
    if (!mounted) return false;
    final esik = AppScope.read(context).esik;
    (Ogrenci, double)? enIyi;
    for (final v in _vektorler) {
      final m = FaceService.enYakin(v, hepsi, haricNo: no);
      if (m != null && (enIyi == null || m.$2 > enIyi.$2)) enIyi = m;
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
    final yuz = YuzVektoru(List.of(_vektorler));
    try {
      final api = apiOf(context);
      // Önce telefona yazılır (internet gerekmez); senkronda sunucuya gider.
      final k = YoklamaKuyrugu.instance;
      if (_guncelleme) {
        await k.ogrenciGuncelle(widget.mevcut!.ogrenciNo, yuzVeri: yuz.toJsonString());
      } else {
        await k.ogrenciKaydet(no, ad, yuz.toJsonString());
      }
      unawaited(k.gonder(api).then((_) {}, onError: (_) {}));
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
