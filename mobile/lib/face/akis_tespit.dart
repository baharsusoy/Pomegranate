import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import 'yuz_girdisi.dart';

/// Bir kamera karesinin tespit sonucu.
class KareSonucu {
  const KareSonucu({required this.yuzler, required this.goruntuBoyutu, required this.sureMs, required this.kare});

  final List<Face> yuzler;

  /// Karenin bellekteki hali: yüz kırpma (tanıma) bunu kullanır.
  final KareVeri kare;

  /// Dik (ekranla aynı yönde) görüntünün boyutu. ML Kit kutuları bu koordinatlarda verir.
  final Size goruntuBoyutu;

  /// Bu karenin dönüştürme + tespit süresi.
  final int sureMs;
}

/// Gezici tarama için canlı akış yüz tespiti.
///
/// Kiosk'taki [FaceService]'ten ayrı tutuldu: o dosya yolundan, `accurate` modda ve
/// en büyük tek yüzle çalışıyor. Burada kamera karesi bellekten okunur, karedeki
/// bütün yüzler döner ve her yüze kareler boyunca sabit kalan bir `trackingId` verilir.
///
/// Ekranın dikey kilitli olduğu varsayılır (GeziciScreen kilitler).
class AkisTespit {
  AkisTespit()
      : _detector = FaceDetector(
          options: FaceDetectorOptions(
            performanceMode: FaceDetectorMode.fast,
            minFaceSize: 0.05, // arka sıralardaki küçük yüzler de bulunsun
            enableTracking: true,
            enableClassification: false,
            enableLandmarks: false,
            enableContours: false, // açık olursa ML Kit yalnızca en belirgin TEK yüzü döndürür
          ),
        );

  final FaceDetector _detector;

  /// Teşhis için: son karenin plane sayısı, ham formatı ve boyutu.
  String formatBilgisi = '';

  Future<KareSonucu?> isle(CameraImage kare, CameraDescription kamera) async {
    final sw = Stopwatch()..start();
    final hazir = _hazirla(kare, kamera);
    if (hazir == null) return null;
    final (input, veri) = hazir;
    final yuzler = await _detector.processImage(input);
    final w = kare.width.toDouble(), h = kare.height.toDouble();
    // Ekran dikey kilitli → dik görüntü her zaman portre (kısa kenar genişlik).
    final boyut = w < h ? Size(w, h) : Size(h, w);
    return KareSonucu(yuzler: yuzler, goruntuBoyutu: boyut, sureMs: sw.elapsedMilliseconds, kare: veri);
  }

  (InputImage, KareVeri)? _hazirla(CameraImage kare, CameraDescription kamera) {
    formatBilgisi = '${kare.planes.length} plane · raw ${kare.format.raw} · ${kare.width}×${kare.height}';

    // Dikey kilitte cihaz dönüşü 0°, kare dönüşü doğrudan sensör açısı.
    final rotation = InputImageRotationValue.fromRawValue(kamera.sensorOrientation);
    if (rotation == null) return null;

    final Uint8List bytes;
    final InputImageFormat format;
    final int bytesPerRow;

    if (Platform.isAndroid) {
      // ML Kit Android, byte girdisinde yalnızca NV21 / YV12 kabul eder.
      if (kare.planes.length == 1) {
        bytes = kare.planes[0].bytes;
        bytesPerRow = kare.planes[0].bytesPerRow;
        format = InputImageFormat.nv21;
      } else if (kare.planes.length == 3) {
        // NV21 istendiği halde bazı cihazlar 3 plane'li YUV420 gönderir → NV21'e çevir.
        bytes = yuv420denNv21(kare);
        bytesPerRow = kare.width;
        format = InputImageFormat.nv21;
      } else {
        return null;
      }
    } else {
      final f = InputImageFormatValue.fromRawValue(kare.format.raw);
      if (f != InputImageFormat.bgra8888 || kare.planes.length != 1) return null;
      bytes = kare.planes[0].bytes;
      bytesPerRow = kare.planes[0].bytesPerRow;
      format = f!;
    }

    final input = InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(kare.width.toDouble(), kare.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: bytesPerRow,
      ),
    );
    final veri = KareVeri(
      bytes: bytes,
      genislik: kare.width,
      yukseklik: kare.height,
      satirAdimi: bytesPerRow,
      bgra: format == InputImageFormat.bgra8888,
      donus: rotation.rawValue,
    );
    return (input, veri);
  }

  Future<void> kapat() => _detector.close();
}

/// 3 plane'li YUV_420_888 kareyi NV21'e (Y düzlemi + VU sırayla) çevirir.
/// Satır sonlarındaki dolgu (bytesPerRow > width) ve pixelStride hesaba katılır.
Uint8List yuv420denNv21(CameraImage kare) {
  final w = kare.width, h = kare.height;
  final y = kare.planes[0], u = kare.planes[1], v = kare.planes[2];
  final cw = w ~/ 2, ch = h ~/ 2;
  final out = Uint8List(w * h + cw * ch * 2);

  var i = 0;
  for (var r = 0; r < h; r++) {
    out.setRange(i, i + w, y.bytes, r * y.bytesPerRow);
    i += w;
  }

  final uPs = u.bytesPerPixel ?? 1, vPs = v.bytesPerPixel ?? 1;
  final uRs = u.bytesPerRow, vRs = v.bytesPerRow;
  final ub = u.bytes, vb = v.bytes;
  for (var r = 0; r < ch; r++) {
    final uSatir = r * uRs, vSatir = r * vRs;
    for (var c = 0; c < cw; c++) {
      out[i++] = vb[vSatir + c * vPs];
      out[i++] = ub[uSatir + c * uPs];
    }
  }
  return out;
}
