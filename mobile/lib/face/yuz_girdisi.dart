import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Bellekteki bir kamera karesi (NV21 ya da BGRA) ve dönüş açısı.
/// Koordinatlar iki türlü: HAM (sensörün verdiği) ve DİK (ekranla aynı yön; ML Kit kutuları).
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

  /// Ham karenin boyutu.
  final int genislik, yukseklik;
  final int satirAdimi;
  final bool bgra;

  /// Dik görüntü için kareyi saat yönünde kaç derece döndürmek gerekir (0/90/180/270).
  final int donus;

  int get dikGenislik => donus % 180 == 0 ? genislik : yukseklik;
  int get dikYukseklik => donus % 180 == 0 ? yukseklik : genislik;

  /// NV21'de VU düzleminin başladığı yer.
  int get _uvBaslangic => satirAdimi * yukseklik;

  bool get gecerli => bgra
      ? bytes.length >= satirAdimi * yukseklik
      : bytes.length >= _uvBaslangic + satirAdimi * (yukseklik ~/ 2);

  /// Dik koordinattaki (u, v) noktasının ham koordinatı.
  (double, double) dikdenHama(double u, double v) => switch (donus) {
        90 => (v, yukseklik - 1 - u),
        180 => (genislik - 1 - u, yukseklik - 1 - v),
        270 => (genislik - 1 - v, u),
        _ => (u, v),
      };

  /// Ham (x, y) noktasının RGB değerini (0–255) [out]'a [i]'den başlayarak model
  /// normalizasyonuyla ((p − 127.5) / 128) yazar. Parlaklık çift doğrusal örneklenir.
  void ornekle(double x, double y, Float32List out, int i) {
    final x0 = x.floor().clamp(0, genislik - 1), y0 = y.floor().clamp(0, yukseklik - 1);
    final x1 = math.min(x0 + 1, genislik - 1), y1 = math.min(y0 + 1, yukseklik - 1);
    final fx = (x - x0).clamp(0.0, 1.0), fy = (y - y0).clamp(0.0, 1.0);
    final b = bytes;
    double r, g, bl;
    if (bgra) {
      double kanal(int k) {
        final a = b[y0 * satirAdimi + x0 * 4 + k] * (1 - fx) + b[y0 * satirAdimi + x1 * 4 + k] * fx;
        final c = b[y1 * satirAdimi + x0 * 4 + k] * (1 - fx) + b[y1 * satirAdimi + x1 * 4 + k] * fx;
        return a * (1 - fy) + c * fy;
      }

      bl = kanal(0);
      g = kanal(1);
      r = kanal(2);
    } else {
      final s = satirAdimi;
      final yy = (b[y0 * s + x0] * (1 - fx) + b[y0 * s + x1] * fx) * (1 - fy) +
          (b[y1 * s + x0] * (1 - fx) + b[y1 * s + x1] * fx) * fy;
      final xr = x.round().clamp(0, genislik - 1), yr = y.round().clamp(0, yukseklik - 1);
      final uv = _uvBaslangic + (yr >> 1) * s + (xr & ~1);
      final vv = b[uv] - 128.0, uu = b[uv + 1] - 128.0;
      r = yy + 1.402 * vv;
      g = yy - 0.344136 * uu - 0.714136 * vv;
      bl = yy + 1.772 * uu;
    }
    out[i] = (r.clamp(0.0, 255.0) - 127.5) / 128.0;
    out[i + 1] = (g.clamp(0.0, 255.0) - 127.5) / 128.0;
    out[i + 2] = (bl.clamp(0.0, 255.0) - 127.5) / 128.0;
  }
}

/// Netlik kontrolünün eşiği: [keskinlik] bunun altındaysa kare oy vermez (model çalışmaz).
///
/// TAHMİNİ DEĞER: telefon görüntüsüyle ölçülmedi. Hazır test görüntülerinde (yüz dahil), 56–250 px
/// yüz boyutlarında net kareler 0,38–0,76, belirgin bulanık kareler (2–3 px Gauss) 0,10–0,18 verdi.
/// 0,20 yalnızca belirgin bulanık kareleri eler. İyi kareler de eleniyorsa (teşhis kaydında net
/// görünen karelerde değer düşükse) düşürülür.
const double minKeskinlik = 0.20;

/// Model girdisinin ([w]×[h], normalize RGB) netliği: parlaklığın 4×4 kutularla küçültülmüş
/// halindeki Laplace varyansının, 8×8 kutularla küçültülmüş halindekine oranı.
///
/// Oran olduğu için ışığa/kontrasta ve yüz boyutuna pek bağlı değil; bulanıklık ince ayrıntıyı kaba
/// ayrıntıdan çok sildiği için düşer. Düz (ayrıntısız) görüntüde 0; yalnızca en ince ölçekte
/// ayrıntı varsa (kaba ölçek düz) çok net sayılır: 10.
double keskinlik(Float32List girdi, int w, int h) {
  double lapVar(int kutu) {
    final gw = w ~/ kutu, gh = h ~/ kutu;
    if (gw < 3 || gh < 3) return 0;
    final s = Float64List(gw * gh);
    for (var y = 0; y < gh * kutu; y++) {
      for (var x = 0; x < gw * kutu; x++) {
        final i = (y * w + x) * 3;
        s[(y ~/ kutu) * gw + x ~/ kutu] += girdi[i] + girdi[i + 1] + girdi[i + 2];
      }
    }
    var top = 0.0, kare = 0.0;
    final n = (gw - 2) * (gh - 2);
    for (var y = 1; y < gh - 1; y++) {
      for (var x = 1; x < gw - 1; x++) {
        final c = y * gw + x;
        final l = s[c - 1] + s[c + 1] + s[c - gw] + s[c + gw] - 4 * s[c];
        top += l;
        kare += l * l;
      }
    }
    // Kutu toplamı kullanıldı (ortalama değil): ölçek iki tarafta farklı, oranı düzelt.
    final olcek = (kutu * kutu * 3) * (kutu * kutu * 3);
    return (kare / n - (top / n) * (top / n)) / olcek;
  }

  final kaba = lapVar(8), ince = lapVar(4);
  if (kaba <= 1e-12) return ince <= 1e-12 ? 0 : 10;
  return ince / kaba;
}

/// Dik koordinattaki yüz kutusunu, kayıttaki gibi %20 paylı kare olarak kırpıp
/// [w]×[h] model girdisine ([r,g,b,r,g,b,...], normalize) çevirir.
/// Tam kare RGB'ye çevrilmez; yalnızca w×h nokta örneklenir.
Float32List? yuzGirdisi(KareVeri k, Rect kutu, int w, int h) {
  if (!k.gecerli) return null;
  final kenar = math.max(kutu.width, kutu.height) * 1.2;
  if (kenar < 20) return null;
  final uw = k.dikGenislik - 1.0, uh = k.dikYukseklik - 1.0;
  final x0 = kutu.center.dx - kenar / 2, y0 = kutu.center.dy - kenar / 2;
  final ax = kenar / w, ay = kenar / h;
  final out = Float32List(w * h * 3);
  var i = 0;
  for (var oy = 0; oy < h; oy++) {
    final v = (y0 + (oy + 0.5) * ay - 0.5).clamp(0.0, uh);
    for (var ox = 0; ox < w; ox++) {
      final u = (x0 + (ox + 0.5) * ax - 0.5).clamp(0.0, uw);
      final (x, y) = k.dikdenHama(u, v);
      k.ornekle(x, y, out, i);
      i += 3;
    }
  }
  return out;
}
