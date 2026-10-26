import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import '../models/models.dart';

/// Bir fotoğraftan çıkarılan yüz.
class YuzOkuma {
  YuzOkuma({required this.embedding, required this.yaw, required this.merkezX, required this.merkezY, required this.genislik, this.gozAcik});

  /// L2-normalize edilmiş embedding.
  final List<double> embedding;

  /// Baş dönüşü (derece). Kayıtta "düz bakıyor mu" kontrolü için.
  final double yaw;

  /// Yüzün fotoğraftaki konumu ve boyutu (0–1, fotoğraf genişliği/yüksekliğine oranla).
  /// Kayıtta "yüz çerçeveye oturdu mu" kontrolü için.
  final double merkezX, merkezY, genislik;

  /// İki gözün açık olma olasılığının küçüğü (0–1). ML Kit veremezse null.
  final double? gozAcik;
}

class YuzBulunamadi implements Exception {
  @override
  String toString() => 'Yüz bulunamadı';
}

/// Yüz tanıma hattı (tamamen telefonda):
///   ML Kit ile yüz tespiti → kırp → 112×112 → MobileFaceNet (TFLite) → vektör.
/// Model dosyası: assets/models/mobilefacenet.tflite (README'ye bak).
class FaceService {
  FaceService._(this._interpreter, this._detector, this._inH, this._inW, this._batch, this._dim);

  static const modelYolu = 'assets/models/mobilefacenet.tflite';

  final Interpreter _interpreter;
  final FaceDetector _detector;
  final int _inH, _inW, _batch, _dim;

  static FaceService? _instance;

  static Future<FaceService> instance() async {
    if (_instance != null) return _instance!;
    final interpreter = await Interpreter.fromAsset(modelYolu);
    final inShape = interpreter.getInputTensor(0).shape; // [1,112,112,3] veya [2,112,112,3]
    final outShape = interpreter.getOutputTensor(0).shape; // [1,192] / [1,128] ...
    final detector = FaceDetector(
      options: FaceDetectorOptions(
        performanceMode: FaceDetectorMode.accurate,
        minFaceSize: 0.15,
        enableClassification: true, // göz açıklığı: canlılık kontrolü için
      ),
    );
    _instance = FaceService._(interpreter, detector, inShape[1], inShape[2], inShape[0], outShape.last);
    return _instance!;
  }

  /// Fotoğraftaki en büyük yüzü okur. Yüz yoksa [YuzBulunamadi] fırlatır.
  Future<YuzOkuma> oku(String dosyaYolu) async {
    final faces = await _detector.processImage(InputImage.fromFilePath(dosyaYolu));
    if (faces.isEmpty) throw YuzBulunamadi();
    faces.sort((a, b) => (b.boundingBox.width * b.boundingBox.height).compareTo(a.boundingBox.width * a.boundingBox.height));
    final f = faces.first;
    final r = f.boundingBox;

    final w = _inW, h = _inH;
    final hazir = await _hazirlaArkaPlanda(dosyaYolu, r.left, r.top, r.width, r.height, w, h);
    if (hazir == null) throw YuzBulunamadi();
    final (girdi, resimW, resimH) = hazir;

    final tekResim = List.generate(
      h,
      (y) => List.generate(w, (x) {
        final i = (y * w + x) * 3;
        return [girdi[i], girdi[i + 1], girdi[i + 2]];
      }),
    );
    final input = List.generate(_batch, (_) => tekResim);
    final output = List.generate(_batch, (_) => List<double>.filled(_dim, 0));
    _interpreter.run(input, output);

    return YuzOkuma(
      embedding: normalize(output.first),
      yaw: f.headEulerAngleY ?? 0,
      merkezX: (r.left + r.width / 2) / resimW,
      merkezY: (r.top + r.height / 2) / resimH,
      genislik: r.width / resimW,
      gozAcik: _gozAcik(f),
    );
  }

  static double? _gozAcik(Face f) {
    final l = f.leftEyeOpenProbability, r = f.rightEyeOpenProbability;
    if (l == null || r == null) return null;
    return math.min(l, r);
  }

  /// Sadece göz durumuna bakar (vektör çıkarmaz, hızlıdır). Canlılık adımı için.
  Future<double?> gozAcikligi(String dosyaYolu) async {
    final faces = await _detector.processImage(InputImage.fromFilePath(dosyaYolu));
    if (faces.isEmpty) throw YuzBulunamadi();
    faces.sort((a, b) => (b.boundingBox.width * b.boundingBox.height).compareTo(a.boundingBox.width * a.boundingBox.height));
    return _gozAcik(faces.first);
  }

  /// En yakın öğrenciyi ve benzerliği döner (eşik uygulamadan). Aynı yüz kontrolü için.
  static (Ogrenci, double)? enYakin(List<double> emb, List<Ogrenci> ogrenciler, {String? haricNo}) {
    Ogrenci? enIyi;
    var skor = -1.0;
    for (final o in ogrenciler) {
      if (o.ogrenciNo == haricNo) continue;
      final v = o.vektor;
      if (v == null) continue;
      for (final e in v.vektorler) {
        final s = kosinus(emb, e);
        if (s > skor) {
          skor = s;
          enIyi = o;
        }
      }
    }
    return enIyi == null ? null : (enIyi, skor);
  }

  static List<double> normalize(List<double> v) {
    var s = 0.0;
    for (final x in v) {
      s += x * x;
    }
    final n = math.sqrt(s);
    if (n == 0) return v;
    return v.map((x) => x / n).toList();
  }

  static double kosinus(List<double> a, List<double> b) {
    if (a.length != b.length) return -1;
    var s = 0.0;
    for (var i = 0; i < a.length; i++) {
      s += a[i] * b[i];
    }
    return s; // ikisi de normalize
  }

  /// En yakın öğrenciyi bulur. Eşiğin altındaysa null.
  static (Ogrenci, double)? eslestir(List<double> emb, List<Ogrenci> ogrenciler, double esik) {
    Ogrenci? enIyi;
    var skor = -1.0;
    for (final o in ogrenciler) {
      final v = o.vektor;
      if (v == null) continue;
      for (final e in v.vektorler) {
        final s = kosinus(emb, e);
        if (s > skor) {
          skor = s;
          enIyi = o;
        }
      }
    }
    if (enIyi == null || skor < esik) return null;
    return (enIyi, skor);
  }
}

/// Yalnızca ilkel değerleri yakalayan closure ile ayrı isolate'te çalıştırır.
Future<(Float32List, int, int)?> _hazirlaArkaPlanda(String yol, double l, double t, double w0, double h0, int w, int h) =>
    Isolate.run(() => _hazirla(yol, l, t, w0, h0, w, h));

/// Isolate içinde: decode → EXIF düzelt → yüzü %20 paylı kare kırp → yeniden boyutlandır
/// → (x-127.5)/128 normalize. ([r,g,b,r,g,b,...], resim genişliği, resim yüksekliği) döner.
(Float32List, int, int)? _hazirla(String yol, double left, double top, double width, double height, int w, int h) {
  final bytes = File(yol).readAsBytesSync();
  final ham = img.decodeImage(bytes);
  if (ham == null) return null;
  final im = img.bakeOrientation(ham);

  final cx = left + width / 2, cy = top + height / 2;
  final kenar = math.max(width, height) * 1.2;
  var x0 = (cx - kenar / 2).round(), y0 = (cy - kenar / 2).round();
  var k = kenar.round();
  x0 = x0.clamp(0, im.width - 1);
  y0 = y0.clamp(0, im.height - 1);
  k = math.min(k, math.min(im.width - x0, im.height - y0));
  if (k < 20) return null;

  final kirp = img.copyCrop(im, x: x0, y: y0, width: k, height: k);
  final kucuk = img.copyResize(kirp, width: w, height: h, interpolation: img.Interpolation.linear);

  final out = Float32List(w * h * 3);
  var i = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = kucuk.getPixel(x, y);
      out[i++] = (p.r - 127.5) / 128.0;
      out[i++] = (p.g - 127.5) / 128.0;
      out[i++] = (p.b - 127.5) / 128.0;
    }
  }
  return (out, im.width, im.height);
}
