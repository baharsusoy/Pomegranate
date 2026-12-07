import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/face/yuz_girdisi.dart';

/// 112×112 normalize RGB girdi; [p] (x, y) → parlaklık (0–255).
Float32List girdi(double Function(int x, int y) p, {int w = 112, int h = 112}) {
  final g = Float32List(w * h * 3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final v = (p(x, y).clamp(0, 255) - 127.5) / 128;
      final i = (y * w + x) * 3;
      g[i] = g[i + 1] = g[i + 2] = v;
    }
  }
  return g;
}

/// Ayrıntılı bir "yüz" yerine: farklı ölçeklerde rastgele lekeler (doğal görüntüye benzer 1/f tayf).
List<double> doku(int n, int tohum) {
  final r = math.Random(tohum);
  final img = List<double>.filled(n * n, 128);
  for (var olcek = 64; olcek >= 2; olcek ~/= 2) {
    final adet = (n ~/ olcek) * (n ~/ olcek);
    for (var k = 0; k < adet; k++) {
      final cx = r.nextInt(n), cy = r.nextInt(n);
      final genlik = (r.nextDouble() - 0.5) * 2 * olcek; // büyük leke güçlü, küçük zayıf
      for (var y = math.max(0, cy - olcek); y < math.min(n, cy + olcek); y++) {
        for (var x = math.max(0, cx - olcek); x < math.min(n, cx + olcek); x++) {
          img[y * n + x] += genlik / 4;
        }
      }
    }
  }
  return img;
}

/// Kutu bulanıklaştırma, [r] yarıçap, [kez] kez.
List<double> bulaniklastir(List<double> img, int n, int r, int kez) {
  var a = img;
  for (var t = 0; t < kez; t++) {
    final b = List<double>.filled(n * n, 0);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        var top = 0.0, say = 0;
        for (var dy = -r; dy <= r; dy++) {
          for (var dx = -r; dx <= r; dx++) {
            final xx = x + dx, yy = y + dy;
            if (xx < 0 || yy < 0 || xx >= n || yy >= n) continue;
            top += a[yy * n + xx];
            say++;
          }
        }
        b[y * n + x] = top / say;
      }
    }
    a = b;
  }
  return a;
}

void main() {
  test('yalnızca en ince ölçekte ayrıntı (kaba ölçek düz) çok net sayılır', () {
    expect(keskinlik(girdi((x, y) => ((x ~/ 4 + y ~/ 4) % 2 == 0) ? 60 : 200), 112, 112), 10);
  });

  test('düz (ayrıntısız) görüntü 0 verir, eşiğin altında', () {
    expect(keskinlik(girdi((_, __) => 120), 112, 112), 0);
    expect(keskinlik(girdi((_, __) => 120), 112, 112) < minKeskinlik, isTrue);
  });

  test('ayrıntılı doku eşiğin üstünde, aynı doku bulanıklaşınca eşiğin altında', () {
    for (final tohum in [1, 2, 3]) {
      final img = doku(112, tohum);
      final net = keskinlik(girdi((x, y) => img[y * 112 + x]), 112, 112);
      final bulanik = bulaniklastir(img, 112, 3, 3);
      final bk = keskinlik(girdi((x, y) => bulanik[y * 112 + x]), 112, 112);
      expect(net, greaterThan(minKeskinlik), reason: 'tohum $tohum net=$net');
      expect(bk, lessThan(minKeskinlik), reason: 'tohum $tohum bulanık=$bk');
      expect(bk, lessThan(net));
    }
  });

  test('ışık/kontrast değişince değer pek değişmez (oran)', () {
    final img = doku(112, 7);
    final normal = keskinlik(girdi((x, y) => img[y * 112 + x]), 112, 112);
    final karanlik = keskinlik(girdi((x, y) => 40 + (img[y * 112 + x] - 128) * 0.4), 112, 112);
    expect(karanlik, closeTo(normal, normal * 0.05));
  });

  test('yavaş değişen desen (bulanık gibi) düşük; sert kenarlı desen yüksek', () {
    final yumusak = keskinlik(girdi((x, y) => 128 + 60 * math.sin(x / 10) * math.cos(y / 12)), 112, 112);
    final sert = keskinlik(girdi((x, y) => (((x + 2) ~/ 6 + (y + 1) ~/ 6) % 2 == 0) ? 60 : 200), 112, 112);
    expect(yumusak, lessThan(minKeskinlik));
    expect(sert, greaterThan(minKeskinlik));
  });
}
