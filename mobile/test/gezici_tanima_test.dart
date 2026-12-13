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
      final oylar = [const Oy('1', 0.67, 0.40), const Oy('1', 0.66, 0.45), const Oy('1', 0.68, 0.41)];
      final (d, no, _) = karar(oylar, a);
      expect(d, IzDurum.kesin);
      expect(no, '1');
    });

    test('tutarlılık: araya başka öğrenci iki kez girerse kesin değil', () {
      final oylar = [
        const Oy('1', 0.67, 0.4), const Oy('2', 0.66, 0.4), const Oy('1', 0.68, 0.4),
        const Oy('2', 0.67, 0.4), const Oy('1', 0.66, 0.4),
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

  group('Sorun 3: kutu yeni yüze geçmesin', () {
    IzGirdisi y(double x, double yy, {int? id, double w = 100}) => IzGirdisi(Rect.fromLTWH(x, yy, w, w), id, 0);
    List<Iz> tara(IzTakipci t, int ms, {int enFazla = 2}) =>
        t.taranacaklar(enFazla: enFazla, minGenislik: 56, maxYaw: 30, zamanMs: ms);

    /// Takipçideki tek izi '1' numaralı öğrenciye kesinleştirir.
    Iz kilitle(IzTakipci t, {String no = '1'}) {
      final iz = t.izler.single;
      for (var i = 0; i < 3; i++) {
        iz.oyEkle(Oy(no, 0.8, 0.4), a, t.kare);
      }
      expect(iz.kilitli, isTrue);
      return iz;
    }

    // ---- Katman 1: takipçi

    test('ML Kit numarası değişince iz aynı kalır ama şüpheli olur', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100, id: 1)]);
      final iz = t.izler.single;
      t.guncelle([y(105, 100, id: 7)]);
      expect(t.izler.single, same(iz));
      expect(iz.supheli, isTrue);
    });

    test('ML Kit numarası aynıysa ya da yeni yüzde numara yoksa şüpheli olmaz', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100, id: 1)]);
      t.guncelle([y(105, 100, id: 1)]);
      t.guncelle([y(110, 100)]);
      expect(t.izler.single.supheli, isFalse);
    });

    test('yakınlık kuralı yalnızca kısa kopmada: 2 kare kayıp → aynı iz', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100)]);
      final iz = t.izler.single;
      t.guncelle([]);
      t.guncelle([]);
      t.guncelle([y(170, 100)]); // IoU ≈ 0,18: örtüşme yetmez, yakınlık kuralı
      expect(t.canlilar.single, same(iz));
    });

    test('3 kareden uzun kopmadan sonra aynı yerde beliren yüz yeni iz olur', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100)]);
      final iz = t.izler.single;
      t.guncelle([]);
      t.guncelle([]);
      t.guncelle([]);
      t.guncelle([y(170, 100)]);
      expect(t.canlilar.single, isNot(same(iz)));
    });

    test('uzun kopmadan sonra kutu örtüşmesiyle eşleşen iz şüpheli olur', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100)]);
      final iz = t.izler.single;
      for (var i = 0; i < 4; i++) {
        t.guncelle([]);
      }
      t.guncelle([y(105, 100)]); // IoU yüksek
      expect(t.canlilar.single, same(iz));
      expect(iz.supheli, isTrue);
    });

    test('elle onaylı iz uzun kopmadan sonra başka yüze geçmez; aynı ML Kit numarasıyla devam eder', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100, id: 1)]);
      final iz = t.izler.single..elleOnayla('9');
      for (var i = 0; i < 4; i++) {
        t.guncelle([]);
      }
      t.guncelle([y(100, 100, id: 2)]); // aynı sandalye, başka kişi
      expect(t.canlilar.single, isNot(same(iz)));
      expect(iz.ogrenciNo, '9'); // elle onay bozulmadı

      final t2 = IzTakipci();
      t2.guncelle([y(100, 100, id: 1)]);
      final iz2 = t2.izler.single..elleOnayla('9');
      for (var i = 0; i < 4; i++) {
        t2.guncelle([]);
      }
      t2.guncelle([y(100, 100, id: 1)]);
      expect(t2.canlilar.single, same(iz2));
    });

    // ---- Katman 2: kilitli izlerin doğrulanması

    test('kilitli iz yaklaşık saniyede bir doğrulanır', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100)]);
      final iz = kilitle(t);
      t.guncelle([y(100, 100)]);
      t.guncelle([y(100, 100)]);
      expect(tara(t, 0), isEmpty); // kilitlendiği an sayaç başlar
      expect(tara(t, 500), isEmpty);
      expect(tara(t, 1000), [iz]);
      t.guncelle([y(100, 100)]);
      t.guncelle([y(100, 100)]);
      expect(tara(t, 1500), isEmpty);
      expect(tara(t, 2000), [iz]);
    });

    test('şüpheli kilitli iz hemen doğrulanır', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100, id: 1)]);
      final iz = kilitle(t);
      t.guncelle([y(100, 100, id: 1)]);
      t.guncelle([y(100, 100, id: 1)]);
      expect(tara(t, 0), isEmpty);
      t.guncelle([y(105, 100, id: 2)]); // telefon başka yüze döndü, ML Kit numarası değişti
      expect(tara(t, 100), [iz]);
    });

    test('doğrulama en sonda: yer yoksa önce yeni yüzler taranır, toplam sınır aşılmaz', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100)]);
      final kilitli = kilitle(t);
      t.guncelle([y(100, 100), y(600, 100)]);
      t.guncelle([y(100, 100), y(600, 100)]);
      final yeni = t.izler.firstWhere((i) => !identical(i, kilitli));
      tara(t, 0, enFazla: 0); // sayacı başlat
      expect(tara(t, 2000, enFazla: 1), [yeni]); // tek yer: yeni yüz kazanır, kilitli bekler
      expect(tara(t, 2000, enFazla: 2), [yeni, kilitli]); // yer artınca kilitli de doğrulanır
    });

    test('doğrulama: aynı öğrenci ve skor düşük eşiğin üstünde → geçer, ret sıfırlanır', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100)]);
      final iz = kilitle(t);
      iz.oyEkle(const Oy('2', 0.8, 0.4), a, 10); // 1 ret
      expect(iz.ret, 1);
      iz.oyEkle(const Oy('1', 0.60, 0.4), a, 20); // 0.60 ≥ dusuk 0.58 → geçer
      expect(iz.ret, 0);
      expect(iz.kilitli, isTrue);
      expect(iz.ogrenciNo, '1');
    });

    test('doğrulama: tek ret kilidi açmaz (tek bulanık kare kutuyu titretmez)', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100)]);
      final iz = kilitle(t);
      iz.oyEkle(const Oy('1', 0.40, 0.3), a, 10); // aynı kişi ama düşük skor → ret
      expect(iz.kilitli, isTrue);
      expect(iz.gorunen, IzDurum.kesin);
      iz.oyEkle(const Oy('1', 0.75, 0.4), a, 20);
      iz.oyEkle(const Oy('2', 0.75, 0.4), a, 30); // ret yine 1: üst üste değil
      expect(iz.kilitli, isTrue);
    });

    test('doğrulama: üst üste 2 ret → kilit açılır, oylar silinir, kutu beyaza döner, sıfırdan taranır', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100)]);
      final iz = kilitle(t);
      iz.oyEkle(const Oy('2', 0.8, 0.4), a, t.kare);
      iz.oyEkle(const Oy('2', 0.8, 0.4), a, t.kare);
      expect(iz.kilitli, isFalse);
      expect(iz.oylar, isEmpty);
      expect(iz.ogrenciNo, isNull);
      expect(iz.gorunen, IzDurum.taraniyor);
      t.guncelle([y(100, 100)]);
      t.guncelle([y(100, 100)]);
      expect(tara(t, 5000), [iz]); // artık yeni yüz gibi taranır
      for (var i = 0; i < 3; i++) {
        iz.oyEkle(const Oy('2', 0.8, 0.4), a, t.kare);
      }
      expect(iz.kilitli, isTrue);
      expect(iz.ogrenciNo, '2'); // B tanındı (A'nın VAR'ı ekranda ayrı tutulur, burada silinmez)
    });

    test('elle onaylı iz doğrulanmaz ve geri alınmaz', () {
      final t = IzTakipci();
      t.guncelle([y(100, 100, id: 1)]);
      final iz = t.izler.single..elleOnayla('9');
      t.guncelle([y(105, 100, id: 2)]); // numara değişti bile
      expect(tara(t, 0), isEmpty);
      expect(tara(t, 10000), isEmpty);
      iz.oyEkle(const Oy('2', 0.9, 0.4), a, 10);
      iz.oyEkle(const Oy('2', 0.9, 0.4), a, 20);
      expect(iz.kilitli, isTrue);
      expect(iz.ogrenciNo, '9');
    });
  });

  group('Sorun 5: uzaktan okuma', () {
    test('zoom: 2× kameranın sınırına sabitlenir, 1× alt sınırın altına inmez', () {
      expect(zoomSeviyesi(2, 1, 8), 2);
      expect(zoomSeviyesi(2, 1, 1.6), 1.6);
      expect(zoomSeviyesi(1, 1, 8), 1);
      expect(zoomSeviyesi(1, 1.2, 8), 1.2);
      expect(zoomSeviyesi(2, 1, 1), 1); // zoom yok
      expect(zoomSeviyesi(2, 1, 0.5), 1); // hatalı max gelirse min'de kalır
    });

    test('küçük yüz ayarı: 72 pikselden dar yüzde 4 oy gerekir, tutarlılık kapalı; 72 ve üstü aynı', () {
      expect(identical(a.yuzIcin(72), a), isTrue);
      expect(identical(a.yuzIcin(150), a), isTrue);
      final k = a.yuzIcin(60);
      expect(k.gerekliOy, 4);
      expect(k.tutarlilik, isFalse);
      expect(k.yuksek, a.yuksek);
      expect(k.dusuk, a.dusuk);
      expect(k.pencere, 5);
    });

    test('küçük yüz: 3 güçlü oy kesin yapmaz, son 5 oyun 4\'ü yapar', () {
      final k = a.yuzIcin(60);
      final uc = [for (var i = 0; i < 3; i++) const Oy('1', 0.80, 0.40)];
      expect(karar(uc, k).$1, IzDurum.tahmin);
      expect(karar(uc, a).$1, IzDurum.kesin); // büyük yüzde eski davranış
      final dort = [...uc, const Oy('2', 0.6, 0.5), const Oy('1', 0.8, 0.4)];
      expect(karar(dort, k).$1, IzDurum.kesin);
    });

    test('küçük yüz: tutarlılık kuralı uygulanmaz, turuncu kalır', () {
      final oylar = [for (var i = 0; i < 5; i++) const Oy('1', 0.67, 0.40)];
      expect(karar(oylar, a).$1, IzDurum.kesin); // büyük yüzde tutarlılıkla kesin
      final (d, no, _) = karar(oylar, a.yuzIcin(60));
      expect(d, IzDurum.tahmin);
      expect(no, '1');
    });

    test('Iz.oyEkle kuralı yüz genişliğine göre seçer', () {
      Iz iz(double w) => Iz(1, Rect.fromLTWH(0, 0, w, w), null, 0);
      final kucuk = iz(60), buyuk = iz(100);
      for (var i = 0; i < 3; i++) {
        kucuk.oyEkle(const Oy('1', 0.8, 0.4), a, i);
        buyuk.oyEkle(const Oy('1', 0.8, 0.4), a, i);
      }
      expect(buyuk.kilitli, isTrue);
      expect(kucuk.kilitli, isFalse);
      expect(kucuk.gorunen, IzDurum.tahmin);
      kucuk.oyEkle(const Oy('1', 0.8, 0.4), a, 3);
      expect(kucuk.kilitli, isTrue);
    });
  });

  group('Sorun 4: tanıma doğruluğu', () {
    test('4.6 tutarlılık alt sınırı eşik − 0,05 (0,70 → 0,65); dusuk aynı kalır', () {
      final e = KararAyari.esiktan(0.70);
      expect(e.tutarliAlt, closeTo(0.65, 1e-9));
      expect(e.dusuk, closeTo(0.58, 1e-9));
      expect(a.tutarliAlt, closeTo(0.65, 1e-9));
      expect(a.yuzIcin(60).tutarliAlt, closeTo(0.65, 1e-9));
    });

    test('4.6 eski gevşek kural: 0,58–0,65 arası tutarlı oylar artık kesin yapmaz, turuncu kalır', () {
      final oylar = [for (var i = 0; i < 5; i++) const Oy('1', 0.62, 0.40)];
      final (d, no, _) = karar(oylar, a);
      expect(d, IzDurum.tahmin);
      expect(no, '1');
    });

    test('4.6 0,65 ve üstünde tutarlı oylar yine kesin', () {
      final oylar = [for (var i = 0; i < 3; i++) const Oy('1', 0.65, 0.40)];
      expect(karar(oylar, a).$1, IzDurum.kesin);
    });

    test('4.5 bulanık kare: oy eklenmez, denendi sayılır, şüphe durur', () {
      final t = IzTakipci();
      t.guncelle([IzGirdisi(const Rect.fromLTWH(0, 0, 100, 100), 1, 0)]);
      final iz = t.izler.single..supheli = true;
      iz.bulanikKare(t.kare, 0.1);
      expect(iz.oylar, isEmpty);
      expect(iz.sonTarama, t.kare);
      expect(iz.sonKeskinlik, 0.1);
      expect(iz.supheli, isTrue);
      expect(t.taranacaklar(enFazla: 2, minGenislik: 56, maxYaw: 20, zamanMs: 0), isEmpty); // aralık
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
