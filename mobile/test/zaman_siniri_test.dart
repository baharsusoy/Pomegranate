import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/face/zaman_siniri.dart';

void main() {
  final t0 = DateTime(2026, 12, 7, 9);
  DateTime ms(int n) => t0.add(Duration(milliseconds: n));

  test('ilk çağrıya izin verir, aralık dolmadan vermez, dolunca verir', () {
    final s = ZamanSiniri(const Duration(milliseconds: 100));
    expect(s.izinVer(ms(0)), isTrue);
    expect(s.izinVer(ms(33)), isFalse);
    expect(s.izinVer(ms(99)), isFalse);
    expect(s.izinVer(ms(100)), isTrue);
    expect(s.izinVer(ms(150)), isFalse);
    expect(s.izinVer(ms(200)), isTrue);
  });

  int islenen(ZamanSiniri s, int kameraKareSn) {
    var n = 0;
    final aralik = 1000000 ~/ kameraKareSn;
    for (var i = 0; i < kameraKareSn; i++) {
      if (s.izinVer(t0.add(Duration(microseconds: i * aralik)))) n++;
    }
    return n;
  }

  ZamanSiniri kareSiniri() =>
      ZamanSiniri(const Duration(microseconds: 1000000 ~/ 10), tolerans: const Duration(milliseconds: 10));

  test('kare hızı: 30 ve 60 kare/sn kamera akışından saniyede 10 kare işlenir', () {
    expect(islenen(kareSiniri(), 30), 10);
    expect(islenen(kareSiniri(), 60), 10);
    expect(islenen(kareSiniri(), 24), inInclusiveRange(8, 9)); // 24 kare/sn'de en yakın: her 3. kare
  });

  test('toleranssız sınır 30 kare/sn\'de hedefin altında kalır (toleransın sebebi)', () {
    expect(islenen(ZamanSiniri(const Duration(milliseconds: 100)), 30), lessThan(10));
  });

  test('onay sesi: 300 ms içinde tanınan birkaç kişiye tek ses', () {
    final s = ZamanSiniri(const Duration(milliseconds: 300));
    final calan = [for (final t in [0, 40, 120, 290, 310, 400, 700]) s.izinVer(ms(t))];
    expect(calan, [true, false, false, false, true, false, true]);
  });

  test('reddedilen çağrı zamanı kaydetmez; sıfırlayınca hemen izin verir', () {
    final s = ZamanSiniri(const Duration(milliseconds: 100));
    s.izinVer(ms(0));
    s.izinVer(ms(90)); // red, sayaç 0'da kalır
    expect(s.izinVer(ms(100)), isTrue);
    s.sifirla();
    expect(s.izinVer(ms(101)), isTrue);
  });
}
