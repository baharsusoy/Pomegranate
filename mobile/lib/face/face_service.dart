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
  YuzOkuma({
    required this.embedding,
    required this.yaw,
    required this.merkezX,
    required this.merkezY,
    required this.genislik,
    this.gozAcik,
    this.roll = 0,
  });

  final List<double> embedding;
  final double yaw;
  final double roll;
  final double merkezX, merkezY, genislik;
  final double? gozAcik;
}

class YuzBulunamadi implements Exception {
  @override
  String toString() => 'Yüz bulunamadı';
}

/// Float32List'i TFLite'ın beklediği little-endian ham bayt görünümüne çevirir.
/// Little-endian cihazlarda (Android/iOS/x86_64) kopyalama yapmaz; tflite_flutter'ın
/// iç içe List'ler için yaptığı 160 bin+ geçici nesne tahsisini tamamen ortadan kaldırır.
Uint8List float32Baytlari(Float32List src) {
  if (Endian.host == Endian.little) {
    return src.buffer.asUint8List(src.offsetInBytes, src.lengthInBytes);
  }
  final out = Uint8List(src.length * 4);
  final bd = ByteData.view(out.buffer);
  for (var i = 0; i < src.length; i++) {
    bd.setFloat32(i * 4, src[i], Endian.little);
  }
  return out;
}

/// İki göz açıklık olasılığından tek bir güvenilir puan çıkarır (0-1).
/// Eski `min(sol, sag)` kuralı gözlük parlaması veya üst ışık gölgesinde tek göz düşünce
/// kaydı kilitliyordu; ortalama değer gerçek göz kırpmayı (ikisi birden düşer) yine yakalar.
double? gozAcikligiDegerlendir(double? sol, double? sag) {
  if (sol == null && sag == null) return null;
  if (sol == null) return sag;
  if (sag == null) return sol;
  return (sol + sag) * 0.5;
}

/// Yüz tanıma hattı (tamamen telefonda):
/// ML Kit yüz tespiti -> kırpma ve eğim düzeltme -> 112×112 -> MobileFaceNet (TFLite) -> vektör.
class FaceService {
  FaceService._(
    this._interpreter,
    this._detector,
    this._inH,
    this._inW,
    this._batch,
    this._dim,
    this._cikisBatch,
  )   : _tekYuzBoyut = _inH * _inW * 3,
        _girdiTamponu = Float32List(_batch * _inH * _inW * 3),
        _cikisTamponu = Float32List(_cikisBatch * _dim);

  static const modelYolu = 'assets/models/mobilefacenet.tflite';

  final Interpreter _interpreter;
  final FaceDetector _detector;
  final int _inH, _inW, _batch, _dim;
  final int _cikisBatch;
  final int _tekYuzBoyut;
  final Float32List _girdiTamponu;
  final Float32List _cikisTamponu;

  static FaceService? _instance;

  static Future<FaceService> instance() async {
    if (_instance != null) return _instance!;
    final interpreter = await _interpreterYukle();
    final inShape = interpreter.getInputTensor(0).shape;
    final outShape = interpreter.getOutputTensor(0).shape;
    final detector = FaceDetector(
      options: FaceDetectorOptions(
        performanceMode: FaceDetectorMode.accurate,
        minFaceSize: 0.15,
        enableClassification: true,
      ),
    );
    _instance = FaceService._(interpreter, detector, inShape[1], inShape[2], inShape[0], outShape.last, outShape.first);
    return _instance!;
  }

  static Future<Interpreter> _interpreterYukle() async {
    final cekirdek = math.min(4, math.max(2, Platform.numberOfProcessors ~/ 2));
    InterpreterOptions? opts;
    try {
      opts = InterpreterOptions()..threads = cekirdek;
      return await Interpreter.fromAsset(modelYolu, options: opts);
    } catch (_) {
      return Interpreter.fromAsset(modelYolu);
    } finally {
      try {
        opts?.delete();
      } catch (_) {}
    }
  }

  /// Fotoğraftaki en büyük yüzü okur. Yüz yoksa [YuzBulunamadi] fırlatır.
  Future<YuzOkuma> oku(String dosyaYolu) async {
    final faces = await _detector.processImage(InputImage.fromFilePath(dosyaYolu));
    if (faces.isEmpty) throw YuzBulunamadi();
    faces.sort((a, b) => (b.boundingBox.width * b.boundingBox.height).compareTo(a.boundingBox.width * a.boundingBox.height));
    final f = faces.first;
    final r = f.boundingBox;
    final roll = f.headEulerAngleZ ?? 0;

    final hazir = await _hazirlaArkaPlanda(dosyaYolu, r.left, r.top, r.width, r.height, _inW, _inH, roll);
    if (hazir == null) throw YuzBulunamadi();
    final (girdi, resimW, resimH) = hazir;

    return YuzOkuma(
      embedding: vektorCikarTek(girdi),
      yaw: f.headEulerAngleY ?? 0,
      roll: roll,
      merkezX: (r.left + r.width / 2) / resimW,
      merkezY: (r.top + r.height / 2) / resimH,
      genislik: r.width / resimW,
      gozAcik: _gozAcik(f),
    );
  }

  int get girdiGenislik => _inW;
  int get girdiYukseklik => _inH;

  /// Tek bir hazır yüz girdisinden L2-normalize vektör çıkarır.
  List<double> vektorCikarTek(Float32List girdi) => vektorCikar([girdi]).first;

  /// Hazır (kırpılmış, normalize, [r,g,b,...]) yüz girdilerinden L2-normalize vektörler çıkarır.
  /// Ham Uint8List girişi ve ByteBuffer çıkışı kullanarak tflite_flutter'ın yavaş List dönüşümünü atlar.
  List<List<double>> vektorCikar(List<Float32List> girdiler) {
    if (girdiler.isEmpty) return const [];
    final ayriAyri = _batch > 1 && _cikisBatch == _batch;
    final adim = ayriAyri ? _batch : 1;
    final sonuc = <List<double>>[];
    final cikisBuffer = _cikisTamponu.buffer;

    for (var i = 0; i < girdiler.length; i += adim) {
      for (var j = 0; j < _batch; j++) {
        final src = girdiler[ayriAyri ? math.min(i + j, girdiler.length - 1) : i];
        _girdiTamponu.setRange(j * _tekYuzBoyut, (j + 1) * _tekYuzBoyut, src);
      }
      _interpreter.run(float32Baytlari(_girdiTamponu), cikisBuffer);
      for (var j = 0; j < adim && i + j < girdiler.length; j++) {
        final bas = j * _dim;
        final ham = List<double>.generate(_dim, (k) => _cikisTamponu[bas + k], growable: false);
        sonuc.add(normalize(ham));
      }
    }
    return sonuc;
  }

  static double? _gozAcik(Face f) => gozAcikligiDegerlendir(f.leftEyeOpenProbability, f.rightEyeOpenProbability);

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
    for (var i = 0; i < v.length; i++) {
      final x = v[i];
      s += x * x;
    }
    final n = math.sqrt(s);
    if (n == 0) return v;
    final inv = 1.0 / n;
    return List<double>.generate(v.length, (i) => v[i] * inv, growable: false);
  }

  static double kosinus(List<double> a, List<double> b) {
    final len = a.length;
    if (len != b.length) return -1;
    var s = 0.0;
    for (var i = 0; i < len; i++) {
      s += a[i] * b[i];
    }
    return s;
  }
}

Future<(Float32List, int, int)?> _hazirlaArkaPlanda(
  String yol,
  double l,
  double t,
  double w0,
  double h0,
  int w,
  int h,
  double roll,
) =>
    Isolate.run(() => _hazirla(yol, l, t, w0, h0, w, h, roll));

/// Isolate içinde: decode -> EXIF düzelt -> eğim hizalamalı %20 paylı kırpma -> normalize.
(Float32List, int, int)? _hazirla(
  String yol,
  double left,
  double top,
  double width,
  double height,
  int w,
  int h,
  double rollDerece,
) {
  final bytes = File(yol).readAsBytesSync();
  final ham = img.decodeImage(bytes);
  if (ham == null) return null;
  final im = img.bakeOrientation(ham);

  final kenar = math.max(width, height) * 1.2;
  if (kenar < 20) return null;

  final cx = left + width * 0.5 - 0.5, cy = top + height * 0.5 - 0.5;
  final yarim = kenar * 0.5;
  final ax = kenar / w, ay = kenar / h;
  final roll = rollDerece.abs() < 2.0 ? 0.0 : rollDerece.clamp(-40.0, 40.0).toDouble();
  final rad = roll * math.pi / 180.0;
  final ca = roll == 0.0 ? 1.0 : math.cos(rad);
  final sa = roll == 0.0 ? 0.0 : math.sin(rad);

  final maxX = im.width - 1, maxY = im.height - 1;
  final out = Float32List(w * h * 3);
  const inv128 = 1.0 / 128.0;
  var i = 0;
  for (var oy = 0; oy < h; oy++) {
    final dy = (oy + 0.5) * ay - yarim;
    final baseU = cx + dy * sa;
    final baseV = cy + dy * ca;
    for (var ox = 0; ox < w; ox++) {
      final dx = (ox + 0.5) * ax - yarim;
      final u = (baseU + dx * ca).clamp(0.0, maxX.toDouble());
      final v = (baseV - dx * sa).clamp(0.0, maxY.toDouble());
      final x0 = u.floor(), y0 = v.floor();
      final x1 = math.min(x0 + 1, maxX), y1 = math.min(y0 + 1, maxY);
      final fx = u - x0, fy = v - y0;
      final omFx = 1.0 - fx, omFy = 1.0 - fy;
      final p00 = im.getPixel(x0, y0), p10 = im.getPixel(x1, y0);
      final p01 = im.getPixel(x0, y1), p11 = im.getPixel(x1, y1);
      final r = (p00.r * omFx + p10.r * fx) * omFy + (p01.r * omFx + p11.r * fx) * fy;
      final g = (p00.g * omFx + p10.g * fx) * omFy + (p01.g * omFx + p11.g * fx) * fy;
      final bl = (p00.b * omFx + p10.b * fx) * omFy + (p01.b * omFx + p11.b * fx) * fy;
      out[i++] = (r - 127.5) * inv128;
      out[i++] = (g - 127.5) * inv128;
      out[i++] = (bl - 127.5) * inv128;
    }
  }
  return (out, im.width, im.height);
}
