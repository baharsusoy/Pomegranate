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
  final KareVeri kare;

  /// Dik (ekranla aynı yönde) görüntünün boyutu. ML Kit kutuları bu koordinatlarda verir.
  final Size goruntuBoyutu;
  final int sureMs;
}

/// Göz landmark'ları varsa göz çizgisinden, yoksa ML Kit `headEulerAngleZ` değerinden
/// kafa eğimini (derece) döner.
double yuzRollDerece(Face f) {
  final sol = f.landmarks[FaceLandmarkType.leftEye]?.position;
  final sag = f.landmarks[FaceLandmarkType.rightEye]?.position;
  if (sol != null && sag != null) {
    return gozdenRollDerece(
      Offset(sol.x.toDouble(), sol.y.toDouble()),
      Offset(sag.x.toDouble(), sag.y.toDouble()),
    );
  }
  return f.headEulerAngleZ ?? 0;
}

/// Canlı kamera akışında yüz tespiti.
/// Ekranın dikey kilitli olduğu varsayılır.
class AkisTespit {
  AkisTespit()
      : _detector = FaceDetector(
          options: FaceDetectorOptions(
            performanceMode: FaceDetectorMode.fast,
            minFaceSize: 0.05,
            enableTracking: true,
            enableClassification: false,
            enableLandmarks: false,
            // Contours açık olursa ML Kit yalnızca en belirgin tek yüzü döndürür.
            enableContours: false,
          ),
        );

  /// Öğrenci kaydı için akış dedektörü: tek yüz odaklı, göz açıklığı ve göz konumu açık.
  AkisTespit.kayit()
      : _detector = FaceDetector(
          options: FaceDetectorOptions(
            performanceMode: FaceDetectorMode.accurate,
            minFaceSize: 0.15,
            enableTracking: false,
            enableClassification: true,
            enableLandmarks: true,
            enableContours: false,
          ),
        );

  final FaceDetector _detector;
  Uint8List? _nv21Tampon;

  /// Teşhis için son karenin plane sayısı, ham formatı ve boyutu.
  String formatBilgisi = '';

  Future<KareSonucu?> isle(CameraImage kare, CameraDescription kamera) async {
    final sw = Stopwatch()..start();
    final hazir = _hazirla(kare, kamera);
    if (hazir == null) return null;
    final (input, veri) = hazir;
    final yuzler = await _detector.processImage(input);
    final w = kare.width.toDouble(), h = kare.height.toDouble();
    final boyut = w < h ? Size(w, h) : Size(h, w);
    return KareSonucu(yuzler: yuzler, goruntuBoyutu: boyut, sureMs: sw.elapsedMilliseconds, kare: veri);
  }

  (InputImage, KareVeri)? _hazirla(CameraImage kare, CameraDescription kamera) {
    formatBilgisi = '${kare.planes.length} plane · raw ${kare.format.raw} · ${kare.width}×${kare.height}';

    final rotation = InputImageRotationValue.fromRawValue(kamera.sensorOrientation);
    if (rotation == null) return null;

    final Uint8List bytes;
    final InputImageFormat format;
    final int bytesPerRow;

    if (Platform.isAndroid) {
      if (kare.planes.length == 1) {
        bytes = kare.planes[0].bytes;
        bytesPerRow = kare.planes[0].bytesPerRow;
        format = InputImageFormat.nv21;
      } else if (kare.planes.length == 3) {
        final hedefBoyut = kare.width * kare.height + (kare.width >> 1) * (kare.height >> 1) * 2;
        var tampon = _nv21Tampon;
        if (tampon == null || tampon.length != hedefBoyut) {
          tampon = Uint8List(hedefBoyut);
          _nv21Tampon = tampon;
        }
        bytes = yuv420denNv21(kare, hedef: tampon);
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

    final veri = KareVeri(
      bytes: bytes,
      genislik: kare.width,
      yukseklik: kare.height,
      satirAdimi: bytesPerRow,
      bgra: format == InputImageFormat.bgra8888,
      donus: rotation.rawValue,
    );
    final input = InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(kare.width.toDouble(), kare.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: veri.etkinSatirAdimi,
      ),
    );
    return (input, veri);
  }

  Future<void> kapat() => _detector.close();
}

/// 3 plane'li YUV_420_888 kareyi NV21'e (Y düzlemi + VU sırayla) çevirir.
/// Satır sonlarındaki dolgu (bytesPerRow > width) ve pixelStride hesaba katılır.
Uint8List yuv420denNv21(CameraImage kare, {Uint8List? hedef}) {
  final w = kare.width, h = kare.height;
  final y = kare.planes[0], u = kare.planes[1], v = kare.planes[2];
  final cw = w >> 1, ch = h >> 1;
  final yBoyut = w * h;
  final toplam = yBoyut + cw * ch * 2;
  final out = (hedef != null && hedef.length == toplam) ? hedef : Uint8List(toplam);

  final yb = y.bytes;
  final yRs = y.bytesPerRow;
  if (yRs == w && yb.length >= yBoyut) {
    out.setRange(0, yBoyut, yb, 0);
  } else {
    var i = 0;
    for (var r = 0; r < h; r++) {
      final src = r * yRs;
      out.setRange(i, i + w, yb, src);
      i += w;
    }
  }

  final uPs = u.bytesPerPixel ?? 1, vPs = v.bytesPerPixel ?? 1;
  final uRs = u.bytesPerRow, vRs = v.bytesPerRow;
  final ub = u.bytes, vb = v.bytes;
  final uLen = ub.length, vLen = vb.length;
  var i = yBoyut;
  if (uPs == 2 && vPs == 2) {
    for (var r = 0; r < ch; r++) {
      var uIdx = r * uRs;
      var vIdx = r * vRs;
      for (var c = 0; c < cw; c++) {
        out[i++] = vIdx < vLen ? vb[vIdx] : 128;
        out[i++] = uIdx < uLen ? ub[uIdx] : 128;
        vIdx += 2;
        uIdx += 2;
      }
    }
  } else {
    for (var r = 0; r < ch; r++) {
      final uSatir = r * uRs, vSatir = r * vRs;
      for (var c = 0; c < cw; c++) {
        final vIdx = vSatir + c * vPs;
        final uIdx = uSatir + c * uPs;
        out[i++] = vIdx < vLen ? vb[vIdx] : 128;
        out[i++] = uIdx < uLen ? ub[uIdx] : 128;
      }
    }
  }
  return out;
}
