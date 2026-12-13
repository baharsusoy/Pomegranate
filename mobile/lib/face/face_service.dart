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
  FaceService._(this._interpreter, this._detector, this._inH, this._inW, this._batch, this._dim, this._cikisBatch);

  static const modelYolu = 'assets/models/mobilefacenet.tflite';

  final Interpreter _interpreter;
  final FaceDetector _detector;
  final int _inH, _inW, _batch, _dim;

  /// Çıkış tensörünün ilk boyutu. Girişle aynıysa batch'teki her eleman ayrı bir yüzdür.
  final int _cikisBatch;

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
    _instance = FaceService._(interpreter, detector, inShape[1], inShape[2], inShape[0], outShape.last, outShape.first);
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

  /// Model girdisinin boyutu (genelde 112×112).
  int get girdiGenislik => _inW;
  int get girdiYukseklik => _inH;

  /// Hazır (kırpılmış, normalize, [r,g,b,r,g,b,...]) yüz girdilerinden L2-normalize vektörler çıkarır.
  /// Gezici tarama kullanır. Model iki yüzü aynı anda alabiliyorsa ikişer ikişer çalıştırır.
  List<List<double>> vektorCikar(List<Float32List> girdiler) {
    final ayriAyri = _batch > 1 && _cikisBatch == _batch;
    final adim = ayriAyri ? _batch : 1;
    final sonuc = <List<double>>[];
    for (var i = 0; i < girdiler.length; i += adim) {
      // Batch dolmuyorsa (ya da model batch'i tek yüz için kullanıyorsa) aynı girdi tekrarlanır.
      final input = List.generate(_batch, (j) => _ucBoyutlu(girdiler[ayriAyri ? math.min(i + j, girdiler.length - 1) : i]));
      final output = List.generate(_cikisBatch, (_) => List<double>.filled(_dim, 0));
      _interpreter.run(input, output);
      for (var j = 0; j < adim && i + j < girdiler.length; j++) {
        sonuc.add(normalize(output[j]));
      }
    }
    return sonuc;
  }

  List<List<List<double>>> _ucBoyutlu(Float32List g) => List.generate(
        _inH,
        (y) => List.generate(_inW, (x) {
          final k = (y * _inW + x) * 3;
          return [g[k], g[k + 1], g[k + 2]];
        }),
      );

  static double? _gozAcik(Face f) {
    final l = f.leftEyeOpenProbability, r = f.rightEyeOpenProbability;
    if (l == null || r == null) return null;
    return math.min(l, r);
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
