import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../face/face_service.dart';
import '../models/models.dart';
import '../settings.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';
import 'ogrenci_secici.dart';

enum _Durum { hazirlaniyor, bekliyor, tanindi, zaten, taninmadi, hata }

/// 3 · Yoklama (kiosk) — kamera sürekli açık; yüz telefonda eşleştirilir,
/// sonra POST /attendance/scan {dersId, ogrenciNo}. "success" → VAR, "ignored" → zaten alındı.
class KioskScreen extends StatefulWidget {
  const KioskScreen({super.key, required this.ders});

  final Ders ders;

  @override
  State<KioskScreen> createState() => _KioskScreenState();
}

class _KioskScreenState extends State<KioskScreen> {
  CameraController? _kamera;
  List<CameraDescription> _kameralar = [];
  FaceService? _yuz;
  List<Ogrenci> _ogrenciler = [];
  int _sayi = 0;

  _Durum _durum = _Durum.hazirlaniyor;
  String _baslik = 'Hazırlanıyor';
  String _alt = 'Kamera ve yüz verileri yükleniyor';

  bool _calisiyor = true;
  bool _mesgul = false;
  final Map<String, DateTime> _sonOkunan = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _baslat());
  }

  @override
  void dispose() {
    _calisiyor = false;
    _kamera?.dispose();
    super.dispose();
  }

  Future<void> _baslat() async {
    final api = apiOf(context);
    // Öğrenci vektörleri ve bugünkü sayı
    try {
      final o = await api.ogrenciler();
      final b = await api.bugunkuYoklama(widget.ders.dersId);
      _ogrenciler = o;
      _sayi = b.length;
    } catch (e) {
      _ayarla(_Durum.hata, 'Sunucuya ulaşılamadı', e.toString());
      return;
    }
    // Yüz modeli (yoksa B planı: listeden seç)
    try {
      _yuz = await FaceService.instance();
    } catch (_) {
      _ayarla(_Durum.hata, 'Yüz modeli yüklenemedi', 'Listeden seçerek devam edebilirsin');
    }
    // Kamera — varsayılan ön kamera (telefon öğrenciye dönük kiosk)
    try {
      _kameralar = await availableCameras();
      final on = _kameralar.where((k) => k.lensDirection == CameraLensDirection.front);
      await _kameraAc(on.isNotEmpty ? on.first : _kameralar.first);
    } catch (e) {
      _ayarla(_Durum.hata, 'Kamera açılamadı', e.toString());
      return;
    }
    if (_yuz != null) {
      _ayarla(_Durum.bekliyor, 'Yüz bekleniyor', 'Çerçeveye bak');
      unawaited(_dongu());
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

  Future<void> _kameraDegistir() async {
    if (_kameralar.length < 2 || _kamera == null) return;
    final simdiki = _kamera!.description;
    final diger = _kameralar.firstWhere((k) => k.lensDirection != simdiki.lensDirection, orElse: () => simdiki);
    _mesgul = true;
    try {
      await _kameraAc(diger);
    } finally {
      _mesgul = false;
    }
  }

  void _ayarla(_Durum d, String baslik, String alt) {
    if (!mounted) return;
    setState(() {
      _durum = d;
      _baslik = baslik;
      _alt = alt;
    });
  }

  Future<void> _bekle(int ms) => Future.delayed(Duration(milliseconds: ms));

  Future<void> _dongu() async {
    while (mounted && _calisiyor) {
      final k = _kamera;
      if (k == null || !k.value.isInitialized || _mesgul || k.value.isTakingPicture) {
        await _bekle(300);
        continue;
      }
      try {
        final foto = await k.takePicture();
        final okuma = await _yuz!.oku(foto.path);
        unawaited(File(foto.path).delete().then((_) {}, onError: (_) {}));
        if (!mounted) return;

        final esik = AppScope.read(context).esik;
        final m = FaceService.eslestir(okuma.embedding, _ogrenciler, esik);
        if (m == null) {
          _ayarla(_Durum.taninmadi, 'Tekrar dene', 'Yüzünü çerçeveye ortala');
          await _bekle(1500);
          continue;
        }
        final o = m.$1;
        final son = _sonOkunan[o.ogrenciNo];
        if (son != null && DateTime.now().difference(son).inSeconds < 8) {
          await _bekle(500);
          continue; // aynı kişi hâlâ kamerada
        }
        _sonOkunan[o.ogrenciNo] = DateTime.now();
        await _gonder(o);
        await _bekle(2000);
        _ayarla(_Durum.bekliyor, 'Yüz bekleniyor', 'Çerçeveye bak');
      } on YuzBulunamadi {
        if (_durum != _Durum.bekliyor) _ayarla(_Durum.bekliyor, 'Yüz bekleniyor', 'Çerçeveye bak');
        await _bekle(350);
      } catch (e) {
        _ayarla(_Durum.hata, 'Bir sorun oldu', e.toString());
        await _bekle(1500);
      }
    }
  }

  Future<void> _gonder(Ogrenci o) async {
    try {
      final r = await apiOf(context).yoklamaAl(widget.ders.dersId, o.ogrenciNo);
      if (!mounted) return;
      if (r.durum == TaramaDurumu.success) {
        setState(() => _sayi++);
        _ayarla(_Durum.tanindi, r.ad ?? o.adSoyad, o.ogrenciNo);
      } else {
        _ayarla(_Durum.zaten, o.adSoyad, o.ogrenciNo);
      }
    } catch (e) {
      _ayarla(_Durum.hata, 'Yoklama gönderilemedi', e.toString());
    }
  }

  Future<void> _listedenSec() async {
    _mesgul = true;
    final o = await ogrenciSec(context, _ogrenciler);
    _mesgul = false;
    if (o != null && mounted) {
      await _gonder(o);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final renk = switch (_durum) {
      _Durum.tanindi => durumRengi(context, 'ok'),
      _Durum.zaten => durumRengi(context, 'warn'),
      _Durum.taninmadi || _Durum.hata => durumRengi(context, 'err'),
      _ => durumRengi(context, ''),
    };
    final (etiket, ikon) = switch (_durum) {
      _Durum.hazirlaniyor => ('Hazırlanıyor', '…'),
      _Durum.bekliyor => ('Hazır', '…'),
      _Durum.tanindi => ('VAR olarak işaretlendi', '✓'),
      _Durum.zaten => ('Zaten alındı', '!'),
      _Durum.taninmadi => ('Tanınmadı', '?'),
      _Durum.hata => ('Hata', '!'),
    };
    final ust = MediaQuery.paddingOf(context).top;
    final k = _kamera;

    return Scaffold(
      backgroundColor: NarColors.bordo,
      body: Stack(children: [
        // Kamera
        Positioned.fill(
          bottom: 260,
          child: Container(
            color: c.cameraBg,
            child: k != null && k.value.isInitialized
                ? ClipRect(
                    child: FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(width: 100, height: 100 * k.value.aspectRatio, child: CameraPreview(k)),
                    ),
                  )
                : Center(child: Icon(Icons.face_outlined, size: 120, color: c.cameraShape)),
          ),
        ),
        // Yüz çerçevesi
        Positioned.fill(
          bottom: 260,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 230,
              height: 290,
              decoration: BoxDecoration(
                border: Border.all(color: renk.halka, width: 4),
                borderRadius: const BorderRadius.all(Radius.elliptical(115, 145)),
              ),
            ),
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
                  Text('${widget.ders.dersKodu} · CANLI', style: NarText.mono(11, color: NarColors.pembe)),
                  Text(widget.ders.dersAdi,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: NarColors.acikPembe, fontSize: 14, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
            if (_kameralar.length > 1) ...[
              const SizedBox(width: 10),
              _YuvarlakButon(icon: Icons.cameraswitch_outlined, etiket: 'Kamerayı değiştir', onTap: _kameraDegistir),
            ],
          ]),
        ),
        // Sonuç paneli
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + MediaQuery.paddingOf(context).bottom),
            decoration: BoxDecoration(color: c.sheetBg, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(
                child: Container(width: 40, height: 5, decoration: BoxDecoration(color: c.line, borderRadius: BorderRadius.circular(3))),
              ),
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Row(children: [
                  Container(
                    width: 60,
                    height: 60,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: renk.renk, shape: BoxShape.circle),
                    child: Text(ikon, style: NarText.display(26, color: c.page == NarColors.bordo ? NarColors.bordo : Colors.white)),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(etiket, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: renk.renk)),
                      const SizedBox(height: 2),
                      Text(_baslik, maxLines: 1, overflow: TextOverflow.ellipsis, style: NarText.display(26, color: c.text)),
                      const SizedBox(height: 2),
                      Text(_alt, maxLines: 2, overflow: TextOverflow.ellipsis, style: NarText.mono(13, color: c.muted)),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: Container(
                    height: 64,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: NarColors.bordo, borderRadius: BorderRadius.circular(14)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('$_sayi', style: NarText.display(24, color: NarColors.acikPembe)),
                      const Text('bugün var', style: TextStyle(fontSize: 12, color: NarColors.gulKurusu)),
                    ]),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Material(
                    color: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: c.page == NarColors.bordo ? c.headerLine : const Color(0xFFEADFE0)),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _listedenSec,
                      child: SizedBox(
                        height: 64,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('Listeden seç', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                            Text('tanınmazsa elle', style: TextStyle(fontSize: 12, color: c.muted)),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              SizedBox(
                height: 52,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.page == NarColors.bordo ? NarColors.parlakNar : NarColors.narKirmizi,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Yoklamayı bitir', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white)),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _YuvarlakButon extends StatelessWidget {
  const _YuvarlakButon({required this.icon, required this.etiket, required this.onTap});

  final IconData icon;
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
            child: SizedBox(width: 44, height: 44, child: Icon(icon, color: NarColors.acikPembe, size: 22)),
          ),
        ),
      );
}
