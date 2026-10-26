import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../face/face_service.dart';
import '../kuyruk.dart';
import '../models/models.dart';
import '../settings.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';
import 'ogrenci_secici.dart';

enum _Durum { hazirlaniyor, bekliyor, canlilik, tanindi, kuyrukta, zaten, taninmadi, hata }

/// 3 · Yoklama (kiosk) — kamera sürekli açık; yüz telefonda eşleştirilir,
/// sonra POST /attendance/scan {dersId, ogrenciNo}. "success" → VAR, "ignored" → zaten alındı.
/// Ayarlar'da açıksa önce canlılık kontrolü (gözlerini kapatıp aç) yapılır.
/// Sunucuya ulaşılamazsa yoklama telefonda kuyruğa alınır ve bağlantı gelince gönderilir;
/// öğrenci vektörleri de önbellekten okunur, yani kiosk internetsiz de tanımaya devam eder.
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
  bool _cevrimdisi = false;
  final _kuyruk = YoklamaKuyrugu.instance;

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
      final (o, onbellekten) = await _kuyruk.ogrencilerOnbellekli(api);
      _ogrenciler = o;
      _cevrimdisi = onbellekten;
    } catch (e) {
      _ayarla(_Durum.hata, 'Sunucuya ulaşılamadı', 'Önbellekte de öğrenci yok: $e');
      return;
    }
    try {
      final b = await api.bugunkuYoklama(widget.ders.dersId);
      _sayi = b.length;
    } catch (_) {
      _cevrimdisi = true;
    }
    if (_kuyruk.bugunku.isNotEmpty) {
      final (gonderilen, _) = await _kuyruk.gonder(api);
      if (gonderilen > 0 && !_cevrimdisi) {
        try {
          _sayi = (await api.bugunkuYoklama(widget.ders.dersId)).length;
        } catch (_) {}
      }
    }
    _sayi += _kuyruk.bekleyenSayisi(widget.ders.dersId);
    // Yüz modeli (yoksa B planı: listeden seç)
    try {
      _yuz = await FaceService.instance();
    } catch (_) {
      _ayarla(_Durum.hata, 'Yüz modeli yüklenemedi', 'Listeden seçerek devam edebilirsin');
    }
    // Kamera — varsayılan arka kamera (hoca telefonu öğrenciye tutar)
    try {
      _kameralar = await availableCameras();
      final arka = _kameralar.where((k) => k.lensDirection == CameraLensDirection.back);
      await _kameraAc(arka.isNotEmpty ? arka.first : _kameralar.first);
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
        final YuzOkuma okuma;
        try {
          okuma = await _yuz!.oku(foto.path);
        } finally {
          unawaited(File(foto.path).delete().then((_) {}, onError: (_) {})); // fotoğraf hiçbir durumda kalmaz
        }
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
        if (AppScope.read(context).canlilik && okuma.gozAcik != null) {
          final canli = await _canlilikDogrula(o);
          if (!mounted) return;
          if (!canli) {
            _ayarla(_Durum.taninmadi, 'Canlılık doğrulanamadı', 'Gözlerini kapatıp açarak tekrar dene');
            await _bekle(1500);
            _ayarla(_Durum.bekliyor, 'Yüz bekleniyor', 'Çerçeveye bak');
            continue;
          }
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

  /// "Gözlerini kapatıp aç": önce kapalı göz karesi, sonra açık gözle aynı kişinin
  /// tekrar tanınması beklenir. Ekrana tutulan bir fotoğraf bu adımı geçemez.
  Future<bool> _canlilikDogrula(Ogrenci o) async {
    final esik = AppScope.read(context).esik;
    _ayarla(_Durum.canlilik, o.adSoyad, 'Gözlerini kısaca kapatıp aç');
    final bitis = DateTime.now().add(const Duration(seconds: 7));
    var kapandi = false;
    while (mounted && _calisiyor && DateTime.now().isBefore(bitis)) {
      final k = _kamera;
      if (k == null || !k.value.isInitialized || _mesgul || k.value.isTakingPicture) {
        await _bekle(150);
        continue;
      }
      try {
        final foto = await k.takePicture();
        try {
          if (!kapandi) {
            final g = await _yuz!.gozAcikligi(foto.path);
            if (g != null && g < 0.25) {
              kapandi = true;
              _ayarla(_Durum.canlilik, o.adSoyad, 'Şimdi gözlerini aç');
            }
          } else {
            final okuma = await _yuz!.oku(foto.path);
            if ((okuma.gozAcik ?? 0) > 0.6) {
              final m = FaceService.eslestir(okuma.embedding, _ogrenciler, esik);
              return m != null && m.$1.ogrenciNo == o.ogrenciNo;
            }
          }
        } finally {
          unawaited(File(foto.path).delete().then((_) {}, onError: (_) {}));
        }
      } on YuzBulunamadi {
        await _bekle(100);
      } catch (_) {
        await _bekle(200);
      }
    }
    return false;
  }

  Future<void> _gonder(Ogrenci o) async {
    final api = apiOf(context);
    if (_kuyruk.kuyrukta(widget.ders.dersId, o.ogrenciNo)) {
      _ayarla(_Durum.zaten, o.adSoyad, '${o.ogrenciNo} · kuyrukta bekliyor');
      return;
    }
    try {
      final r = await api.yoklamaAl(widget.ders.dersId, o.ogrenciNo);
      if (!mounted) return;
      if (_cevrimdisi) {
        setState(() => _cevrimdisi = false);
        unawaited(_kuyruk.gonder(api).then((_) {
          if (mounted) setState(() {});
        }));
      }
      if (r.durum == TaramaDurumu.success) {
        setState(() => _sayi++);
        _ayarla(_Durum.tanindi, r.ad ?? o.adSoyad, o.ogrenciNo);
      } else {
        _ayarla(_Durum.zaten, o.adSoyad, o.ogrenciNo);
      }
    } on ApiException catch (e) {
      if (!e.baglanti) {
        _ayarla(_Durum.hata, 'Yoklama gönderilemedi', e.toString());
        return;
      }
      // Bağlantı yok: telefonda sakla, bağlantı gelince gönderilir.
      await _kuyruk.ekle(widget.ders, o);
      if (!mounted) return;
      setState(() {
        _cevrimdisi = true;
        _sayi++;
      });
      _ayarla(_Durum.kuyrukta, o.adSoyad, '${o.ogrenciNo} · bağlantı gelince gönderilecek');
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
      _Durum.tanindi || _Durum.kuyrukta => durumRengi(context, 'ok'),
      _Durum.zaten || _Durum.canlilik => durumRengi(context, 'warn'),
      _Durum.taninmadi || _Durum.hata => durumRengi(context, 'err'),
      _ => durumRengi(context, ''),
    };
    final (etiket, ikon) = switch (_durum) {
      _Durum.hazirlaniyor => ('Hazırlanıyor', '…'),
      _Durum.bekliyor => ('Hazır', '…'),
      _Durum.canlilik => ('Canlılık kontrolü', '◉'),
      _Durum.tanindi => ('VAR olarak işaretlendi', '✓'),
      _Durum.kuyrukta => ('VAR · çevrimdışı kaydedildi', '✓'),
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
                  Text(
                    _cevrimdisi
                        ? '${widget.ders.dersKodu} · ÇEVRİMDIŞI · ${_kuyruk.bekleyenSayisi(widget.ders.dersId)} bekliyor'
                        : '${widget.ders.dersKodu} · CANLI',
                    style: NarText.mono(11, color: _cevrimdisi ? const Color(0xFFF2B33D) : NarColors.pembe),
                  ),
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
