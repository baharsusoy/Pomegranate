import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/face/gezici_tanima.dart';
import 'package:pomegranate_mobile/face/teshis_kaydi.dart';

void main() {
  const a = KararAyari(yuksek: 0.70, dusuk: 0.58);
  final saat = DateTime(2026, 12, 7, 9, 15, 20);

  test('oy, bulanık ve olay satırları başlıkla aynı sayıda alan yazar', () {
    final t = TeshisKaydi(saat: () => saat);
    final iz = Iz(7, const Rect.fromLTWH(0, 0, 80, 80), 1, 0)..sonKeskinlik = 0.41;
    const oy = Oy('2201', 0.7312, 0.5021);
    iz.oyEkle(oy, a, 1);
    t.oy(iz, oy, dogrulama: false);
    t.bulanik(iz, 0.12);
    t.olay('elle', iz, '2201');
    expect(t.csv.startsWith('\uFEFF${TeshisKaydi.baslik}\n'), isTrue); // Excel için BOM
    final satirlar = t.csv.substring(1).trimRight().split('\n');
    expect(satirlar.first, TeshisKaydi.baslik);
    expect(satirlar.length, 4);
    final alan = TeshisKaydi.baslik.split(';').length;
    for (final s in satirlar.skip(1)) {
      expect(s.split(';').length, alan, reason: s);
    }
    expect(satirlar[1], '2026-12-07T09:15:20.000;oy;7;2201;0.7312;0.5021;0.2291;80;0.4100;0;tahmin');
    expect(satirlar[2].split(';').sublist(1, 4), ['bulanik', '7', '']);
    expect(satirlar[3].split(';').sublist(1, 4), ['elle', '7', '2201']);
  });

  test('sınır dolunca yeni satır yazılmaz', () {
    final t = TeshisKaydi(saat: () => saat, enFazlaSatir: 2);
    final iz = Iz(1, const Rect.fromLTWH(0, 0, 80, 80), null, 0);
    for (var i = 0; i < 5; i++) {
      t.bulanik(iz, 0.1);
    }
    expect(t.satirSayisi, 2);
    expect(t.dolu, isTrue);
  });
}
