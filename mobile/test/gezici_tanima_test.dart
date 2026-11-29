import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/face/gezici_tanima.dart';
import 'package:pomegranate_mobile/face/yuz_girdisi.dart';
import 'package:pomegranate_mobile/models/models.dart';

void main() {
  const a = KararAyari(yuksek: 0.70, dusuk: 0.58);

  group('karar', () {
    test('oy yoksa taranıyor', () {
      expect(karar([], a).$1, IzDurum.taraniyor);
    });

    test('tek güçlü oy kesin yapmaz, tahmin gösterir', () {
      final (d, no, _) = karar([const Oy('1', 0.80, 0.50)], a);
      expect(d, IzDurum.tahmin);
      expect(no, '1');
    });

    test('aynı kişiye 3 güçlü oy → kesin', () {
      final oylar = [const Oy('1', 0.80, 0.50), const Oy('1', 0.75, 0.55), const Oy('1', 0.78, 0.40)];
      final (d, no, s) = karar(oylar, a);
      expect(d, IzDurum.kesin);
      expect(no, '1');
      expect(s, 0.80);
    });

    test('skor yüksek ama 2. aday çok yakınsa kesin değil', () {
      final oylar = [for (var i = 0; i < 5; i++) const Oy('1', 0.80, 0.78)];
      expect(karar(oylar, a).$1, IzDurum.tahmin);
    });

    test('oylar iki kişi arasında bölünürse kesin değil', () {
      final oylar = [
        const Oy('1', 0.80, 0.5), const Oy('2', 0.81, 0.5), const Oy('1', 0.79, 0.5), const Oy('2', 0.8, 0.5),
      ];
      expect(karar(oylar, a).$1, IzDurum.tahmin);
    });

    test('hep düşük skor → bilinmiyor', () {
      final oylar = [const Oy('1', 0.40, 0.3), const Oy('2', 0.45, 0.3)];
      expect(karar(oylar, a).$1, IzDurum.bilinmiyor);
    });

    test('yalnızca son 5 oy sayılır', () {
      final oylar = [
        const Oy('1', 0.9, 0.4), const Oy('1', 0.9, 0.4), const Oy('1', 0.9, 0.4), // eski
        for (var i = 0; i < 5; i++) const Oy('2', 0.60, 0.55), // fark küçük → tahmin
      ];
      final (d, no, _) = karar(oylar, a);
      expect(d, IzDurum.tahmin);
      expect(no, '2');
    });

    test('tutarlılık: skor eşiğin altında ama aynı kişi açık farkla 3 kez → kesin', () {
      final oylar = [const Oy('1', 0.64, 0.40), const Oy('1', 0.62, 0.45), const Oy('1', 0.66, 0.41)];
      final (d, no, _) = karar(oylar, a);
      expect(d, IzDurum.kesin);
      expect(no, '1');
    });

    test('tutarlılık: araya başka öğrenci iki kez girerse kesin değil', () {
      final oylar = [
        const Oy('1', 0.64, 0.4), const Oy('2', 0.63, 0.4), const Oy('1', 0.62, 0.4),
        const Oy('2', 0.64, 0.4), const Oy('1', 0.65, 0.4),
      ];
      expect(karar(oylar, a).$1, IzDurum.tahmin);
    });

    test('tutarlılık: fark 0,08 altındaysa sayılmaz', () {
      final oylar = [for (var i = 0; i < 5; i++) const Oy('1', 0.65, 0.60)];
      expect(karar(oylar, a).$1, IzDurum.tahmin);
    });

    test('düşük eşiğin altındaki tutarlı oylar kesin yapmaz', () {
      final oylar = [for (var i = 0; i < 5; i++) const Oy('1', 0.50, 0.20)];
      expect(karar(oylar, a).$1, IzDurum.bilinmiyor);
    });
  });

  test('AdayVektor: öğrenilen vektörler kayıttakilere eklenir; yüzü olmayan da öğrenilenle aday olur', () {
    final kayitli = Ogrenci(ogrenciId: 1, ogrenciNo: '1', adSoyad: 'A', yuzVeri: YuzVektoru([[1.0, 0.0]]).toJsonString());
    final yuzsuz = Ogrenci(ogrenciId: 2, ogrenciNo: '2', adSoyad: 'B');
    final hic = Ogrenci(ogrenciId: 3, ogrenciNo: '3', adSoyad: 'C');
    final l = AdayVektor.hazirla([kayitli, yuzsuz, hic], ogrenilen: {
      '1': [[0.0, 1.0]],
      '2': [[0.6, 0.8]],
    });
    expect(l.map((x) => x.ogrenci.ogrenciNo), ['1', '2']);
    expect(l[0].vektorler.length, 2);
    expect(oyVer([0.0, 1.0], l).ogrenciNo, '1'); // öğrenilen vektörle eşleşti
  });

  group('IzTakipci', () {
    IzGirdisi y(double x, double yy, {int? id}) => IzGirdisi(Rect.fromLTWH(x, yy, 100, 100), id, 0);

    test('küçük harekette ML Kit numarası değişse de iz aynı kalır', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100, id: 1)]);
      final ilk = t.izler.single.id;
      t.guncelle([y(110, 105, id: 7)]); // ML Kit yeni numara verdi
      expect(t.izler.single.id, ilk);
    });

    test('hızlı harekette (örtüşme yok) yakınlık ile eşleşir', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100)]);
      final ilk = t.izler.single.id;
      t.guncelle([y(160, 100)]); // 60 px kaydı, IoU düşük
      expect(t.izler.single.id, ilk);
    });

    test('uzaktaki yeni yüz yeni iz açar; kaybolan iz bir süre sonra silinir', () {
      final t = IzTakipci(kayipSiniri: 2);
      t.guncelle([y(100, 100)]);
      t.guncelle([y(600, 600)]);
      expect(t.izler.length, 2);
      expect(t.canlilar.length, 1);
      t.guncelle([y(600, 600)]);
      t.guncelle([y(600, 600)]);
      expect(t.izler.length, 1);
    });

    test('aynı öğrenci iki yüze verilmez; kesin olan kazanır', () {
      final t = IzTakipci();
      t.guncelle([y(0, 0), y(500, 0)]);
      final kesin = t.izler[0], diger = t.izler[1];
      for (var i = 0; i < 3; i++) {
        kesin.oyEkle(const Oy('1', 0.8, 0.4), a, i);
      }
      diger.oyEkle(const Oy('1', 0.65, 0.4), a, 0);
      t.tekillestir();
      expect(kesin.gorunen, IzDurum.kesin);
      expect(diger.gorunen, IzDurum.bilinmiyor);
    });

    test('taranacaklar: küçük ve yan yüzler denenmez, kilitli olan denenmez', () {
      final t = IzTakipci();
      t.guncelle([
        IzGirdisi(const Rect.fromLTWH(0, 0, 100, 100), null, 0),
        IzGirdisi(const Rect.fromLTWH(300, 0, 30, 30), null, 0), // küçük
        IzGirdisi(const Rect.fromLTWH(600, 0, 100, 100), null, 45), // yan
      ]);
      final l = t.taranacaklar(enFazla: 5, minGenislik: 56, maxYaw: 30);
      expect(l.length, 1);
      expect(t.izler[1].gorunen, IzDurum.uzak);
      t.izler[0].elleOnayla('9');
      t.guncelle([
        IzGirdisi(const Rect.fromLTWH(0, 0, 100, 100), null, 0),
      ]);
      t.guncelle([IzGirdisi(const Rect.fromLTWH(0, 0, 100, 100), null, 0)]);
      expect(t.taranacaklar(enFazla: 5, minGenislik: 56, maxYaw: 30), isEmpty);
    });
  });

  group('KareVeri', () {
    // 4×2 ham kare, Y = 10·x + y, renk nötr (UV = 128).
    KareVeri kare(int donus) {
      const w = 4, h = 2;
      final b = Uint8List(w * h + w * (h ~/ 2));
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          b[y * w + x] = 10 * x + y;
        }
      }
      for (var i = w * h; i < b.length; i++) {
        b[i] = 128;
      }
      return KareVeri(bytes: b, genislik: w, yukseklik: h, satirAdimi: w, bgra: false, donus: donus);
    }

    test('90°: dik görüntü saat yönünde döndürülmüş ham kare', () {
      final k = kare(90);
      expect((k.dikGenislik, k.dikYukseklik), (2, 4));
      // Ham sol üst (0,0) → dik sağ üst (1,0)
      expect(k.dikdenHama(1, 0), (0.0, 0.0));
      // Ham sağ üst (3,0) → dik sağ alt (1,3)
      expect(k.dikdenHama(1, 3), (3.0, 0.0));
    });

    test('270°: ön kamera', () {
      final k = kare(270);
      // Ham sol üst (0,0) → dik sol alt (0,3)
      expect(k.dikdenHama(0, 3), (0.0, 0.0));
    });

    test('örnekleme: nötr renkte RGB = Y, normalize', () {
      final k = kare(0);
      final out = Float32List(3);
      k.ornekle(2, 1, out, 0); // Y = 21
      for (final v in out) {
        expect(v, closeTo((21 - 127.5) / 128, 1e-6));
      }
    });

    test('yuzGirdisi doğru boyutta çıktı verir', () {
      final g = yuzGirdisi(kare(90), const Rect.fromLTWH(0, 0, 20, 20), 8, 8);
      expect(g, isNotNull);
      expect(g!.length, 8 * 8 * 3);
    });
  });
}
