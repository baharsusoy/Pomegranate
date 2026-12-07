import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Bellekteki bir kamera karesi (NV21 ya da BGRA) ve dönüş açısı.
/// Koordinatlar iki türlü: ham (sensörün verdiği) ve dik (ekranla aynı yön; ML Kit kutuları).
class KareVeri {
  KareVeri({
    required this.bytes,
    required this.genislik,
    required this.yukseklik,
    required this.satirAdimi,
    required this.bgra,
    required this.donus,
  });

  final Uint8List bytes;
  final int genislik, yukseklik;
  final int satirAdimi;
  final bool bgra;

  /// Dik görüntü için kareyi saat yönünde kaç derece döndürmek gerekir (0/90/180/270).
  final int donus;

  int get dikGenislik => donus % 180 == 0 ? genislik : yukseklik;
  int get dikYukseklik => donus % 180 == 0 ? yukseklik : genislik;

  /// CameraX/bazı cihazlar NV21 buffer'ını sıkı paketleyip (w*h*3/2) bytesPerRow'u dolgulu
  /// bildirebiliyor. Bu durumda gerçek satır adımı [genislik]'tir; aksi halde kare haksız yere
  /// geçersiz sayılıp tüm yüzler atlanır.
  int get etkinSatirAdimi {
    if (bgra) return satirAdimi >= genislik * 4 ? satirAdimi : genislik * 4;
    final adim = satirAdimi > 0 ? satirAdimi : genislik;
    final dolguluBoyut = adim * (yukseklik + (yukseklik >> 1));
    final sikiBoyut = genislik * (yukseklik + (yukseklik >> 1));
    if (adim > genislik && bytes.length < dolguluBoyut && bytes.length >= sikiBoyut) {
      return genislik;
    }
    return adim;
  }

  bool get gecerli {
    if (genislik <= 0 || yukseklik <= 0) return false;
    final s = etkinSatirAdimi;
    return bgra ? bytes.length >= s * yukseklik : bytes.length >= s * yukseklik + s * (yukseklik >> 1);
  }

  /// Dik koordinattaki (u, v) noktasının ham koordinatı.
  (double, double) dikdenHama(double u, double v) => switch (donus) {
        90 => (v, yukseklik - 1 - u),
        180 => (genislik - 1 - u, yukseklik - 1 - v),
        270 => (genislik - 1 - v, u),
        _ => (u, v),
      };

  /// Ham (x, y) noktasının RGB değerini [out]'a [i]'den başlayarak ((p - 127.5) / 128) yazar.
  void ornekle(double x, double y, Float32List out, int i) {
    final s = etkinSatirAdimi;
    final maxX = genislik - 1, maxY = yukseklik - 1;
    final x0 = x.floor().clamp(0, maxX), y0 = y.floor().clamp(0, maxY);
    final x1 = x0 < maxX ? x0 + 1 : maxX;
    final y1 = y0 < maxY ? y0 + 1 : maxY;
    final fx = (x - x0).clamp(0.0, 1.0), fy = (y - y0).clamp(0.0, 1.0);
    final omFx = 1.0 - fx, omFy = 1.0 - fy;
    final b = bytes;
    double r, g, bl;
    if (bgra) {
      final r0 = y0 * s, r1 = y1 * s;
      final c00 = r0 + (x0 << 2), c10 = r0 + (x1 << 2);
      final c01 = r1 + (x0 << 2), c11 = r1 + (x1 << 2);
      bl = (b[c00] * omFx + b[c10] * fx) * omFy + (b[c01] * omFx + b[c11] * fx) * fy;
      g = (b[c00 + 1] * omFx + b[c10 + 1] * fx) * omFy + (b[c01 + 1] * omFx + b[c11 + 1] * fx) * fy;
      r = (b[c00 + 2] * omFx + b[c10 + 2] * fx) * omFy + (b[c01 + 2] * omFx + b[c11 + 2] * fx) * fy;
    } else {
      final r0 = y0 * s, r1 = y1 * s;
      final yy = (b[r0 + x0] * omFx + b[r0 + x1] * fx) * omFy + (b[r1 + x0] * omFx + b[r1 + x1] * fx) * fy;
      final xr = x.round().clamp(0, maxX), yr = y.round().clamp(0, maxY);
      var uv = s * yukseklik + (yr >> 1) * s + (xr & ~1);
      final maxUv = b.length - 2;
      if (uv > maxUv) uv = maxUv;
      final vv = b[uv] - 128.0, uu = b[uv + 1] - 128.0;
      r = yy + 1.402 * vv;
      g = yy - 0.344136 * uu - 0.714136 * vv;
      bl = yy + 1.772 * uu;
    }
    const inv128 = 1.0 / 128.0;
    out[i] = (r.clamp(0.0, 255.0) - 127.5) * inv128;
    out[i + 1] = (g.clamp(0.0, 255.0) - 127.5) * inv128;
    out[i + 2] = (bl.clamp(0.0, 255.0) - 127.5) * inv128;
  }
}

/// Netlik eşiği: [keskinlik] bunun altındaysa kare oy vermez.
/// 56-180 px yüzlerde hafif yumuşak uzak kareleri (0.17+) kaçırmadan belirgin bulanık
/// (sigma >= 2.5, ~0.09-0.13) ve düz kareleri (0.0) eler.
const double minKeskinlik = 0.14;

/// ML Kit göz landmark'larından kafa eğimini (derece) hesaplar; [Face.headEulerAngleZ] ile
/// aynı işaret kuralını kullanır (saat yönünün tersine eğim pozitif).
double gozdenRollDerece(Offset solGoz, Offset sagGoz) {
  var dx = solGoz.dx - sagGoz.dx;
  var dy = solGoz.dy - sagGoz.dy;
  if (dx.abs() < 1e-3 && dy.abs() < 1e-3) return 0;
  // Göz sırası ters geldiyse yüzü 180 derece çevirmemek için vektörü düzelt.
  if (dx < 0) {
    dx = -dx;
    dy = -dy;
  }
  return -math.atan2(dy, dx) * 180.0 / math.pi;
}

/// Model girdisinin ([w]×[h], normalize RGB) netliği: parlaklığın 4×4 kutularla küçültülmüş
/// halindeki Laplace varyansının, 8×8 kutularla küçültülmüş halindekine oranı.
double keskinlik(Float32List girdi, int w, int h) {
  double lapVar(int kutu) {
    final gw = w ~/ kutu, gh = h ~/ kutu;
    if (gw < 3 || gh < 3) return 0;
    final s = Float64List(gw * gh);
    final limitY = gh * kutu, limitX = gw * kutu;
    for (var y = 0; y < limitY; y++) {
      final gyOff = (y ~/ kutu) * gw;
      final rowOff = y * w;
      for (var x = 0; x < limitX; x++) {
        final i = (rowOff + x) * 3;
        s[gyOff + (x ~/ kutu)] += girdi[i] + girdi[i + 1] + girdi[i + 2];
      }
    }
    var top = 0.0, kare = 0.0;
    final n = (gw - 2) * (gh - 2);
    for (var y = 1; y < gh - 1; y++) {
      final row = y * gw;
      for (var x = 1; x < gw - 1; x++) {
        final c = row + x;
        final l = s[c - 1] + s[c + 1] + s[c - gw] + s[c + gw] - 4.0 * s[c];
        top += l;
        kare += l * l;
      }
    }
    final olcek = (kutu * kutu * 3) * (kutu * kutu * 3);
    return (kare / n - (top / n) * (top / n)) / olcek;
  }

  final kaba = lapVar(8), ince = lapVar(4);
  if (kaba <= 1e-12) return ince <= 1e-12 ? 0 : 10;
  return ince / kaba;
}

/// Dik koordinattaki yüz kutusunu %20 paylı kare olarak kırpıp [w]×[h] model girdisine çevirir.
/// [rollDerece] verilirse (ML Kit `headEulerAngleZ` veya [gozdenRollDerece]) yüzü merkez
/// etrafında düzleştirir; 0 derecede mevcut kayıtlarla birebir aynı kırpmayı üretir.
Float32List? yuzGirdisi(KareVeri k, Rect kutu, int w, int h, {double rollDerece = 0}) {
  if (!k.gecerli) return null;
  final kenar = math.max(kutu.width, kutu.height) * 1.2;
  if (kenar < 20) return null;

  final uw = k.dikGenislik - 1.0, uh = k.dikYukseklik - 1.0;
  final cx = kutu.center.dx - 0.5, cy = kutu.center.dy - 0.5;
  final yarim = kenar * 0.5;
  final ax = kenar / w, ay = kenar / h;

  final roll = rollDerece.abs() < 2.0 ? 0.0 : rollDerece.clamp(-40.0, 40.0).toDouble();
  final double ca, sa;
  if (roll == 0.0) {
    ca = 1.0;
    sa = 0.0;
  } else {
    final rad = roll * math.pi / 180.0;
    ca = math.cos(rad);
    sa = math.sin(rad);
  }

  final b = k.bytes;
  final s = k.etkinSatirAdimi;
  final uvBas = s * k.yukseklik;
  final maxUv = b.length - 2;
  final maxX = k.genislik - 1, maxY = k.yukseklik - 1;
  final maxXd = maxX.toDouble(), maxYd = maxY.toDouble();
  final donus = k.donus;
  final bgra = k.bgra;
  const inv128 = 1.0 / 128.0;

  final out = Float32List(w * h * 3);
  var i = 0;

  for (var oy = 0; oy < h; oy++) {
    final dy = (oy + 0.5) * ay - yarim;
    final baseU = cx + dy * sa;
    final baseV = cy + dy * ca;
    for (var ox = 0; ox < w; ox++) {
      final dx = (ox + 0.5) * ax - yarim;
      var u = baseU + dx * ca;
      var v = baseV - dx * sa;
      if (u < 0.0) {
        u = 0.0;
      } else if (u > uw) {
        u = uw;
      }
      if (v < 0.0) {
        v = 0.0;
      } else if (v > uh) {
        v = uh;
      }

      final double x, y;
      if (donus == 90) {
        x = v;
        y = maxYd - u;
      } else if (donus == 270) {
        x = maxXd - v;
        y = u;
      } else if (donus == 180) {
        x = maxXd - u;
        y = maxYd - v;
      } else {
        x = u;
        y = v;
      }

      var x0 = x.floor();
      var y0 = y.floor();
      if (x0 < 0) {
        x0 = 0;
      } else if (x0 > maxX) {
        x0 = maxX;
      }
      if (y0 < 0) {
        y0 = 0;
      } else if (y0 > maxY) {
        y0 = maxY;
      }
      final x1 = x0 < maxX ? x0 + 1 : maxX;
      final y1 = y0 < maxY ? y0 + 1 : maxY;
      var fx = x - x0;
      var fy = y - y0;
      if (fx < 0.0) {
        fx = 0.0;
      } else if (fx > 1.0) {
        fx = 1.0;
      }
      if (fy < 0.0) {
        fy = 0.0;
      } else if (fy > 1.0) {
        fy = 1.0;
      }
      final omFx = 1.0 - fx, omFy = 1.0 - fy;
      final r0 = y0 * s, r1 = y1 * s;

      double r, g, bl;
      if (bgra) {
        final c00 = r0 + (x0 << 2), c10 = r0 + (x1 << 2);
        final c01 = r1 + (x0 << 2), c11 = r1 + (x1 << 2);
        bl = (b[c00] * omFx + b[c10] * fx) * omFy + (b[c01] * omFx + b[c11] * fx) * fy;
        g = (b[c00 + 1] * omFx + b[c10 + 1] * fx) * omFy + (b[c01 + 1] * omFx + b[c11 + 1] * fx) * fy;
        r = (b[c00 + 2] * omFx + b[c10 + 2] * fx) * omFy + (b[c01 + 2] * omFx + b[c11 + 2] * fx) * fy;
      } else {
        final yy = (b[r0 + x0] * omFx + b[r0 + x1] * fx) * omFy + (b[r1 + x0] * omFx + b[r1 + x1] * fx) * fy;
        var xr = (x + 0.5).floor();
        var yr = (y + 0.5).floor();
        if (xr < 0) {
          xr = 0;
        } else if (xr > maxX) {
          xr = maxX;
        }
        if (yr < 0) {
          yr = 0;
        } else if (yr > maxY) {
          yr = maxY;
        }
        var uv = uvBas + (yr >> 1) * s + (xr & ~1);
        if (uv > maxUv) uv = maxUv;
        final vv = b[uv] - 128.0, uu = b[uv + 1] - 128.0;
        r = yy + 1.402 * vv;
        g = yy - 0.344136 * uu - 0.714136 * vv;
        bl = yy + 1.772 * uu;
      }

      if (r < 0.0) {
        r = 0.0;
      } else if (r > 255.0) {
        r = 255.0;
      }
      if (g < 0.0) {
        g = 0.0;
      } else if (g > 255.0) {
        g = 255.0;
      }
      if (bl < 0.0) {
        bl = 0.0;
      } else if (bl > 255.0) {
        bl = 255.0;
      }

      out[i] = (r - 127.5) * inv128;
      out[i + 1] = (g - 127.5) * inv128;
      out[i + 2] = (bl - 127.5) * inv128;
      i += 3;
    }
  }
  return out;
}
