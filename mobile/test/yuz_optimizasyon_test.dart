import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/face/face_service.dart';
import 'package:pomegranate_mobile/face/gezici_tanima.dart';
import 'package:pomegranate_mobile/face/yuz_girdisi.dart';
import 'package:pomegranate_mobile/models/models.dart';

/// Asimetrik parlaklık deseni üretir (eğim düzeltme doğrulaması için).
double _desen(double x, double y, double cx, double cy) {
  final dx = x - cx, dy = y - cy;
  final solGoz = math.exp(-((dx + 16) * (dx + 16) + (dy + 12) * (dy + 12)) / 32.0);
  final sagGoz = math.exp(-((dx - 16) * (dx - 16) + (dy + 12) * (dy + 12)) / 32.0);
  final agiz = math.exp(-((dx * dx) / 140.0 + (dy - 18) * (dy - 18) / 24.0));
  final ben = math.exp(-((dx - 22) * (dx - 22) + (dy - 8) * (dy - 8)) / 18.0);
  return (190.0 - 120.0 * solGoz - 120.0 * sagGoz - 90.0 * agiz - 110.0 * ben).clamp(10.0, 245.0);
}

KareVeri _nv21DesenKaresi(int dikW, int dikH, int donus, {double egimDerece = 0}) {
  final hamW = donus % 180 == 0 ? dikW : dikH;
  final hamH = donus % 180 == 0 ? dikH : dikW;
  final bytes = Uint8List(hamW * hamH + hamW * (hamH >> 1));
  bytes.fillRange(hamW * hamH, bytes.length, 128);
  final k = KareVeri(bytes: bytes, genislik: hamW, yukseklik: hamH, satirAdimi: hamW, bgra: false, donus: donus);

  final cx = dikW / 2.0, cy = dikH / 2.0;
  final rad = egimDerece * math.pi / 180.0;
  final ca = math.cos(rad), sa = math.sin(rad);

  // Dik görüntüde saat yönünün tersine egimDerece döndürülmüş desen (ML Kit headEulerAngleZ kuralı).
  for (var v = 0; v < dikH; v++) {
    for (var u = 0; u < dikW; u++) {
      final du = u - cx, dv = v - cy;
      final origX = cx + du * ca - dv * sa;
      final origY = cy + du * sa + dv * ca;
      final val = _desen(origX, origY, cx, cy).round().clamp(0, 255);
      final (hx, hy) = k.dikdenHama(u.toDouble(), v.toDouble());
      final ix = hx.round().clamp(0, hamW - 1);
      final iy = hy.round().clamp(0, hamH - 1);
      bytes[iy * hamW + ix] = val;
    }
  }
  return k;
}

double _korelasyon(Float32List a, Float32List b) {
  var ma = 0.0, mb = 0.0;
  for (var i = 0; i < a.length; i++) {
    ma += a[i];
    mb += b[i];
  }
  ma /= a.length;
  mb /= b.length;
  var pay = 0.0, da = 0.0, db = 0.0;
  for (var i = 0; i < a.length; i++) {
    final xa = a[i] - ma, xb = b[i] - mb;
    pay += xa * xb;
    da += xa * xa;
    db += xb * xb;
  }
  return pay / math.sqrt(da * db);
}

List<double> _birim(List<double> v) => FaceService.normalize(v);

void main() {
  group('KareVeri NV21/BGRA dayanıklılığı', () {
    test('sıkı paketli NV21 buffer + dolgulu bytesPerRow geldiğinde kare geçerli kalır', () {
      const w = 160, h = 120;
      final siki = Uint8List(w * h + w * (h >> 1))..fillRange(0, w * h, 140)..fillRange(w * h, w * h + w * (h >> 1), 128);
      final k = KareVeri(bytes: siki, genislik: w, yukseklik: h, satirAdimi: 192, bgra: false, donus: 90);
      expect(k.etkinSatirAdimi, w);
      expect(k.gecerli, isTrue);
      final g = yuzGirdisi(k, const Rect.fromLTWH(20, 20, 60, 60), 32, 32);
      expect(g, isNotNull);
      expect(g!.length, 32 * 32 * 3);
    });

    test('tek boyutlu (odd) NV21 karede kenar kırpma sınır aşımı yapmaz', () {
      const w = 65, h = 65;
      final bytes = Uint8List(w * h + w * (h >> 1))..fillRange(0, w * h, 128)..fillRange(w * h, w * h + w * (h >> 1), 128);
      final k = KareVeri(bytes: bytes, genislik: w, yukseklik: h, satirAdimi: w, bgra: false, donus: 0);
      expect(k.gecerli, isTrue);
      final g = yuzGirdisi(k, const Rect.fromLTWH(40, 40, 30, 30), 24, 24);
      expect(g, isNotNull);
      expect(g!.every((v) => v.isFinite), isTrue);
    });

    test('BGRA8888 kanal sırası RGB olarak doğru örneklenir', () {
      const w = 40, h = 40;
      final bytes = Uint8List(w * h * 4);
      for (var i = 0; i < bytes.length; i += 4) {
        bytes[i] = 30; // B
        bytes[i + 1] = 120; // G
        bytes[i + 2] = 220; // R
        bytes[i + 3] = 255; // A
      }
      final k = KareVeri(bytes: bytes, genislik: w, yukseklik: h, satirAdimi: w * 4, bgra: true, donus: 0);
      final g = yuzGirdisi(k, const Rect.fromLTWH(8, 8, 24, 24), 8, 8)!;
      expect(g[0], closeTo((220 - 127.5) / 128.0, 1e-4));
      expect(g[1], closeTo((120 - 127.5) / 128.0, 1e-4));
      expect(g[2], closeTo((30 - 127.5) / 128.0, 1e-4));
    });
  });

  group('Kafa eğimi düzeltme (roll alignment)', () {
    test('eğik kafa 0, 90 ve 270 derece kamera dönüşlerinde dik şablona hizalanır', () {
      const kutu = Rect.fromLTWH(50, 50, 100, 100);
      for (final donus in [0, 90, 270]) {
        final dik = _nv21DesenKaresi(200, 200, donus, egimDerece: 0);
        final ref = yuzGirdisi(dik, kutu, 64, 64)!;
        for (final aci in [20.0, -25.0]) {
          final egik = _nv21DesenKaresi(200, 200, donus, egimDerece: aci);
          final ham = yuzGirdisi(egik, kutu, 64, 64)!;
          final duz = yuzGirdisi(egik, kutu, 64, 64, rollDerece: aci)!;
          final korHam = _korelasyon(ref, ham);
          final korDuz = _korelasyon(ref, duz);
          expect(korDuz, greaterThan(0.95), reason: 'donus=$donus aci=$aci korDuz=$korDuz');
          expect(korDuz, greaterThan(korHam + 0.15), reason: 'donus=$donus aci=$aci ham=$korHam duz=$korDuz');
        }
      }
    });

    test('gozdenRollDerece ML Kit headEulerAngleZ işaret kuralıyla uyumludur', () {
      expect(gozdenRollDerece(const Offset(140, 100), const Offset(80, 100)), closeTo(0, 1e-6));
      // Kafa sola yattığında (CCW +20°), ekranda sağdaki göz (solGoz) yukarı çıkar (y küçülür).
      final rad = 20 * math.pi / 180;
      final solGoz = Offset(100 + 30 * math.cos(rad), 100 - 30 * math.sin(rad));
      final sagGoz = Offset(100 - 30 * math.cos(rad), 100 + 30 * math.sin(rad));
      expect(gozdenRollDerece(solGoz, sagGoz), closeTo(20.0, 1e-4));
      // Ters sırada verilse de yüzü 180 derece çevirmez.
      expect(gozdenRollDerece(sagGoz, solGoz), closeTo(20.0, 1e-4));
    });
  });

  group('Göz açıklığı ve düz bayt tamponu', () {
    test('gözlük yansımasında tek göz düşse de kayıt kilitlenmez; gerçek göz kırpma reddedilir', () {
      expect(gozAcikligiDegerlendir(0.92, 0.88), closeTo(0.90, 1e-6));
      // Tek göz cam parlamasında 0.08, diğeri 0.82 -> ortalama 0.45 (>= 0.30 geçer).
      expect(gozAcikligiDegerlendir(0.08, 0.82)!, greaterThanOrEqualTo(0.30));
      // Gerçek göz kırpmada iki göz birden düşer -> reddedilir.
      expect(gozAcikligiDegerlendir(0.06, 0.11)!, lessThan(0.30));
      // Tek göz null ise diğer göz kullanılır.
      expect(gozAcikligiDegerlendir(null, 0.75), 0.75);
      expect(gozAcikligiDegerlendir(null, null), isNull);
    });

    test('float32Baytlari değerleri little-endian kayıpsız aktarır', () {
      final f = Float32List.fromList([-1.0, -0.5, 0.0, 0.25, 0.99609375]);
      final bytes = float32Baytlari(f);
      expect(bytes.length, f.length * 4);
      final bd = ByteData.sublistView(bytes);
      for (var i = 0; i < f.length; i++) {
        expect(bd.getFloat32(i * 4, Endian.little), closeTo(f[i], 1e-6));
      }
    });
  });

  group('Aykırı vektör eleme, galeri merkezleme ve iz havuzu', () {
    test('aykiriVektorleriEle 3 kareden bozuk olanı eler, sağlamları tutar', () {
      final iyi1 = _birim([1.0, 0.05, 0.0, 0.0]);
      final iyi2 = _birim([1.0, -0.05, 0.0, 0.0]);
      final bozuk = _birim([0.1, 0.1, 1.0, 0.0]);
      final temiz = aykiriVektorleriEle([bozuk, iyi1, iyi2]);
      expect(temiz.length, 2);
      expect(temiz, isNot(contains(bozuk)));
    });

    test('aykiriVektorleriEle tüm kareler dağınıksa listeyi boşaltmaz', () {
      final v1 = _birim([1, 0, 0]);
      final v2 = _birim([0, 1, 0]);
      final v3 = _birim([0, 0, 1]);
      expect(aykiriVektorleriEle([v1, v2, v3]).length, 3);
    });

    test('kayitVektorTutarliMi tutarsız kareyi reddeder', () {
      final v1 = _birim([1, 0, 0, 0]);
      expect(kayitVektorTutarliMi(_birim([0.95, 0.2, 0, 0]), [v1]), isTrue);
      expect(kayitVektorTutarliMi(_birim([0.1, 0.99, 0, 0]), [v1]), isFalse);
    });

    test('GaleriIndeksi anizotropik büyük galeride yanlış benzerliği düşürür', () {
      final rnd = math.Random(11);
      final ortakYon = List<double>.generate(32, (i) => i == 0 ? 1.0 : 0.0);
      final adaylar = <AdayVektor>[];
      for (var s = 0; s < 20; s++) {
        final kimlik = List<double>.generate(32, (i) => i == 0 ? 0.0 : rnd.nextDouble() - 0.5);
        final v = _birim([for (var i = 0; i < 32; i++) 0.7 * ortakYon[i] + 0.7 * kimlik[i]]);
        final o = Ogrenci(ogrenciId: s, ogrenciNo: '$s', adSoyad: 'Ogr $s');
        adaylar.add(AdayVektor(o, [v]));
      }
      final indeks = GaleriIndeksi(adaylar);
      expect(indeks.merkezlemeKatsayisi, greaterThan(0.5));

      // İlk öğrenciye benzemeyen bir başka öğrencinin skorunu ham vs merkezli karşılaştır.
      final sorgu = adaylar[0].vektorler.first;
      final hamOy = oyVer(sorgu, adaylar);
      final merkOy = indeks.oyVer(sorgu);
      expect(merkOy.ogrenciNo, '0');
      expect(merkOy.ikinciSkor, lessThan(hamOy.ikinciSkor));
      expect(merkOy.fark, greaterThan(hamOy.fark));
    });

    test('Iz.havuzVektor gürültülü karelerde skoru iyileştirir ve yüz değişince sıfırlanır', () {
      final gercek = _birim(List<double>.generate(16, (i) => i == 0 ? 1.0 : 0.0));
      final k1 = _birim([1.0, 0.45, 0.0, 0.0, ...List.filled(12, 0.0)]);
      final k2 = _birim([1.0, -0.45, 0.30, 0.0, ...List.filled(12, 0.0)]);
      final k3 = _birim([1.0, 0.0, -0.30, 0.0, ...List.filled(12, 0.0)]);

      final iz = Iz(1, const Rect.fromLTWH(0, 0, 100, 100), 1, 0);
      final s1 = FaceService.kosinus(iz.havuzVektor(k1), gercek);
      iz.havuzVektor(k2);
      final s3 = FaceService.kosinus(iz.havuzVektor(k3), gercek);
      expect(s3, greaterThan(s1 + 0.05));

      // Ani kişi değişimi (kosinüs < 0.50): havuz sıfırlanır, eski kişiyle karışmaz.
      final baska = _birim([0.0, 0.0, 0.0, 1.0, ...List.filled(12, 0.0)]);
      final yeni = iz.havuzVektor(baska);
      expect(FaceService.kosinus(yeni, baska), closeTo(1.0, 1e-6));
    });

    test('yakın net yüzde 2 ardışık çok güçlü oy hızlı kesinleştirir; küçük yüzde 4 oy gerekir', () {
      const a = KararAyari(yuksek: 0.70, dusuk: 0.58);
      final ikiGuclu = [const Oy('1', 0.82, 0.55), const Oy('1', 0.80, 0.52)];
      expect(karar(ikiGuclu, a).$1, IzDurum.kesin);
      expect(karar(ikiGuclu, a.yuzIcin(60)).$1, IzDurum.tahmin);
    });

    test('yeni yüz ilk 2 oyda ardışık karelerde taranır, sonra normal aralığa geçer', () {
      const a = KararAyari(yuksek: 0.70, dusuk: 0.58);
      final t = IzTakipci();
      t.guncelle([const IzGirdisi(Rect.fromLTWH(0, 0, 100, 100), 1, 0)]);
      final iz = t.izler.single;
      expect(t.taranacaklar(enFazla: 2, minGenislik: 56, maxYaw: 20, aralik: 2), [iz]);
      iz.oyEkle(const Oy('1', 0.65, 0.55), a, t.kare);

      // 1 kare sonra (henüz 1 oyu var) hemen taranabilir.
      t.guncelle([const IzGirdisi(Rect.fromLTWH(0, 0, 100, 100), 1, 0)]);
      expect(t.taranacaklar(enFazla: 2, minGenislik: 56, maxYaw: 20, aralik: 2), [iz]);
      iz.oyEkle(const Oy('1', 0.65, 0.55), a, t.kare);

      // 2 oyu olduktan sonra 1 kare sonra taranmaz, 2 kare bekler.
      t.guncelle([const IzGirdisi(Rect.fromLTWH(0, 0, 100, 100), 1, 0)]);
      expect(t.taranacaklar(enFazla: 2, minGenislik: 56, maxYaw: 20, aralik: 2), isEmpty);
      t.guncelle([const IzGirdisi(Rect.fromLTWH(0, 0, 100, 100), 1, 0)]);
      expect(t.taranacaklar(enFazla: 2, minGenislik: 56, maxYaw: 20, aralik: 2), [iz]);
    });
  });
}
