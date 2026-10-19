import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../face/face_service.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';

/// 5 · Öğrenci kaydı / yüz tanıtma.
///  * Yeni öğrenci → POST /students/enroll
///  * [mevcut] verilirse "Yeniden tanıt" → PUT /students/{no} (yalnızca yüz verisi)
/// 3 açı (düz, sağa, sola) çekilir; her biri vektöre çevrilir, fotoğraf saklanmaz.
class OgrenciKayitScreen extends StatefulWidget {
  const OgrenciKayitScreen({super.key, this.mevcut});

  final Ogrenci? mevcut;

  @override
  State<OgrenciKayitScreen> createState() => _OgrenciKayitScreenState();
}

class _OgrenciKayitScreenState extends State<OgrenciKayitScreen> {
  static const _acilar = ['Düz', 'Sağa', 'Sola'];
  static const _yonerge = ['Kameraya düz bak', 'Başını hafifçe sağa çevir', 'Başını hafifçe sola çevir'];

  late final TextEditingController _ad = TextEditingController(text: widget.mevcut?.adSoyad ?? '');
  late final TextEditingController _no = TextEditingController(text: widget.mevcut?.ogrenciNo ?? '');
  bool _riza = false;

  CameraController? _kamera;
  List<CameraDescription> _kameralar = [];
  FaceService? _yuz;
  String? _kameraHata;

  final List<List<double>> _vektorler = [];
  double? _ilkYanYaw;
  bool _cekiyor = false;
  bool _kaydediyor = false;
  String? _uyari;

  bool get _tamam => _vektorler.length >= 3;
  bool get _guncelleme => widget.mevcut != null;

  @override
  void initState() {
    super.initState();
    _hazirla();
  }

  @override
  void dispose() {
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
      final on = _kameralar.where((k) => k.lensDirection == CameraLensDirection.front);
      await _kameraAc(on.isNotEmpty ? on.first : _kameralar.first);
    } catch (e) {
      if (mounted) setState(() => _kameraHata = 'Kamera açılamadı: $e');
    }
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

  Future<void> _cek() async {
    final k = _kamera;
    if (k == null || _yuz == null || _cekiyor || _tamam) return;
    setState(() {
      _cekiyor = true;
      _uyari = null;
    });
    try {
      final foto = await k.takePicture();
      final okuma = await _yuz!.oku(foto.path);
      unawaited(File(foto.path).delete().then((_) {}, onError: (_) {}));
      final adim = _vektorler.length;
      final yaw = okuma.yaw;
      String? sorun;
      if (adim == 0 && yaw.abs() > 12) sorun = 'Düz bakması gerekiyor.';
      if (adim >= 1 && yaw.abs() < 12) sorun = 'Başını biraz daha çevirmeli.';
      if (adim == 2 && _ilkYanYaw != null && yaw.sign == _ilkYanYaw!.sign) sorun = 'Bu sefer diğer tarafa çevirmeli.';
      if (sorun != null) {
        setState(() => _uyari = sorun);
        return;
      }
      if (adim == 1) _ilkYanYaw = yaw;
      setState(() => _vektorler.add(okuma.embedding));
    } on YuzBulunamadi {
      setState(() => _uyari = 'Yüz bulunamadı, çerçeveye ortala.');
    } catch (e) {
      setState(() => _uyari = 'Çekilemedi: $e');
    } finally {
      if (mounted) setState(() => _cekiyor = false);
    }
  }

  void _tekrar() {
    if (_vektorler.isEmpty) return;
    setState(() {
      _vektorler.removeLast();
      if (_vektorler.length < 2) _ilkYanYaw = null;
      _uyari = null;
    });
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
    final yuz = YuzVektoru(List.of(_vektorler));
    try {
      final api = apiOf(context);
      if (_guncelleme) {
        await api.ogrenciGuncelle(widget.mevcut!.ogrenciNo, yuz: yuz);
      } else {
        await api.ogrenciKaydet(no, ad, yuz);
      }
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
    final adim = _vektorler.length;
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
                  onPressed: () {
                    final s = _kamera?.description;
                    if (s == null) return;
                    _kameraAc(_kameralar.firstWhere((x) => x.lensDirection != s.lensDirection, orElse: () => s));
                  },
                  icon: Icon(Icons.cameraswitch_outlined, color: c.headerMuted),
                ),
            ]),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(
                        height: 5,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(3),
                          color: i < adim ? const Color(0xFF5FD39B) : (i == adim ? c.headerAccent : c.headerLine),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        i < adim ? '✓ ${_acilar[i]}' : '${i + 1} · ${_acilar[i]}',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: i == adim ? c.headerText : c.headerMuted),
                      ),
                    ]),
                  ),
                ],
              ]),
            ),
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
                          _tamam ? '3 açı tamam, kaydedebilirsin' : _yonerge[adim],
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
                onPressed: adim == 0 ? null : _tekrar,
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
                  onPressed: _cekiyor || _kaydediyor ? null : (_tamam ? _kaydet : _cek),
                  icon: Icon(_tamam ? Icons.check : Icons.photo_camera_outlined),
                  label: Text(
                    _kaydediyor ? 'Kaydediliyor…' : (_tamam ? 'Kaydet' : (_cekiyor ? 'Okunuyor…' : 'Fotoğrafı çek')),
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
