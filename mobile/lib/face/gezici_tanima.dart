import 'dart:math' as math;
import 'dart:ui';

import '../models/models.dart';
import 'face_service.dart';

/// Gezici taramada bir yüzün (izin) ekranda nasıl göründüğü.
enum IzDurum {
  /// Henüz tanınmaya çalışılmadı / ilk oylar bekleniyor → beyaz kutu.
  taraniyor,

  /// Çok küçük ya da çok yana dönük; tanıma denenmiyor → soluk kutu, "yaklaş".
  uzak,

  /// Kimseye benzemiyor → kırmızı kutu, "?".
  bilinmiyor,

  /// Bir öğrenciye benziyor ama emin değil → turuncu kutu, "Ad Soyad?".
  tahmin,

  /// Emin → yeşil kutu, "Ad Soyad". Yoklamaya VAR yazılır.
  kesin,
}

/// Bir öğrencinin önceden çözülmüş yüz vektörleri (her karede JSON çözmemek için).
class AdayVektor {
  AdayVektor(this.ogrenci, this.vektorler);

  final Ogrenci ogrenci;

  /// Kayıttaki vektörler + hocanın onaylarından öğrenilen canlı görüntü vektörleri.
  final List<List<double>> vektorler;

  /// [ogrenilen]: öğrenci no → telefonda saklanan ek vektörler (hoca onayından).
  static List<AdayVektor> hazirla(List<Ogrenci> ogrenciler, {Map<String, List<List<double>>> ogrenilen = const {}}) => [
        for (final o in ogrenciler)
          if ([...?o.vektor?.vektorler, ...?ogrenilen[o.ogrenciNo]] case final v when v.isNotEmpty) AdayVektor(o, v),
      ];
}

/// Tek bir karedeki tek bir tanıma denemesinin sonucu.
class Oy {
  const Oy(this.ogrenciNo, this.skor, this.ikinciSkor);

  /// En benzeyen öğrenci (aday yoksa null).
  final String? ogrenciNo;

  /// En iyi benzerlik ve EN İYİ İKİNCİ ÖĞRENCİNİN benzerliği.
  final double skor, ikinciSkor;

  double get fark => skor - ikinciSkor;
}

/// Vektörü bütün adaylarla karşılaştırır; en iyi öğrenciyi ve ondan sonraki
/// en iyi (başka) öğrencinin skorunu döner.
Oy oyVer(List<double> emb, List<AdayVektor> adaylar) {
  String? enIyi;
  var s1 = -1.0, s2 = -1.0;
  for (final a in adaylar) {
    var s = -1.0;
    for (final v in a.vektorler) {
      final k = FaceService.kosinus(emb, v);
      if (k > s) s = k;
    }
    if (s > s1) {
      s2 = s1;
      s1 = s;
      enIyi = a.ogrenci.ogrenciNo;
    } else if (s > s2) {
      s2 = s;
    }
  }
  return Oy(enIyi, s1, s2);
}

/// Karar eşikleri.
class KararAyari {
  const KararAyari({
    required this.yuksek,
    required this.dusuk,
    this.marj = 0.05,
    this.tutarliMarj = 0.08,
    this.gerekliOy = 3,
    this.pencere = 5,
  });

  /// Ayarlar'daki eşik: bu ve üstü "güçlü" oy.
  final double yuksek;

  /// Bunun altı kimseye benzemiyor sayılır.
  final double dusuk;

  /// Güçlü oy için 1. öğrencinin 2. öğrenciden en az bu kadar önde olması gerekir.
  final double marj;

  /// Tutarlılık kuralı: skor [yuksek]'e ulaşmasa da (canlı video karesi kayıt fotoğrafından
  /// düşük kalitede olduğu için sık olur) aynı öğrenci [dusuk] üstünde ve 2. adaydan en az bu kadar
  /// önde, son oyların en az [gerekliOy]'unda çıkıyorsa ve başka öğrenci araya girmiyorsa → kesin.
  final double tutarliMarj;

  /// Son [pencere] oyun en az bu kadarı aynı öğrenciye güçlü oy olmalı → kesin.
  final int gerekliOy;
  final int pencere;

  factory KararAyari.esiktan(double esik) => KararAyari(yuksek: esik, dusuk: esik - 0.12);
}

/// Oylardan durum çıkarır: (durum, öğrenciNo, skor).
(IzDurum, String?, double) karar(List<Oy> oylar, KararAyari a) {
  if (oylar.isEmpty) return (IzDurum.taraniyor, null, 0);
  final son = oylar.length > a.pencere ? oylar.sublist(oylar.length - a.pencere) : oylar;

  // Kesin: aynı öğrenciye yeterince güçlü oy.
  final guclu = <String, int>{};
  final enYuksek = <String, double>{};
  for (final o in son) {
    final no = o.ogrenciNo;
    if (no == null) continue;
    enYuksek[no] = math.max(enYuksek[no] ?? -1, o.skor);
    if (o.skor >= a.yuksek && o.fark >= a.marj) guclu[no] = (guclu[no] ?? 0) + 1;
  }
  for (final e in guclu.entries) {
    if (e.value >= a.gerekliOy) return (IzDurum.kesin, e.key, enYuksek[e.key]!);
  }

  // Kesin (tutarlılık): aynı öğrenci açık farkla tekrar tekrar en üstte, başkası en fazla bir kez.
  final tutarli = <String, int>{};
  for (final o in son) {
    final no = o.ogrenciNo;
    if (no != null && o.skor >= a.dusuk && o.fark >= a.tutarliMarj) tutarli[no] = (tutarli[no] ?? 0) + 1;
  }
  if (tutarli.isNotEmpty) {
    final enIyi = tutarli.entries.reduce((x, y) => y.value > x.value ? y : x);
    final digerleri = tutarli.values.fold(0, (t, n) => t + n) - enIyi.value;
    if (enIyi.value >= a.gerekliOy && digerleri <= 1) return (IzDurum.kesin, enIyi.key, enYuksek[enIyi.key]!);
  }

  // Tahmin: düşük eşiğin üstündeki oyların skor ağırlıklı en olası öğrencisi.
  final agirlik = <String, double>{};
  for (final o in son) {
    final no = o.ogrenciNo;
    if (no != null && o.skor >= a.dusuk) agirlik[no] = (agirlik[no] ?? 0) + o.skor;
  }
  if (agirlik.isNotEmpty) {
    final enIyi = agirlik.entries.reduce((x, y) => y.value > x.value ? y : x).key;
    return (IzDurum.tahmin, enIyi, enYuksek[enIyi]!);
  }

  // İki ve daha fazla denemede kimseye benzemedi.
  final maks = son.map((o) => o.skor).reduce(math.max);
  if (son.length >= 2) return (IzDurum.bilinmiyor, null, maks);
  return (IzDurum.taraniyor, null, maks);
}

/// Takipçiye verilen bir karedeki tek yüz.
class IzGirdisi {
  const IzGirdisi(this.kutu, this.mlkitId, this.yaw);

  final Rect kutu;
  final int? mlkitId;
  final double yaw;
}

/// Kareler boyunca izlenen tek bir yüz.
class Iz {
  Iz(this.id, this.kutu, this.mlkitId, this.yaw) : hamKutu = kutu;

  final int id;

  /// Ekranda çizilen (yumuşatılmış) kutu ve kırpma için son ham kutu — dik görüntü koordinatında.
  Rect kutu, hamKutu;
  int? mlkitId;
  double yaw;

  /// Kaç karedir görünmüyor.
  int gorulmeyen = 0;

  /// Boyut ve açı tanıma için uygun mu (son karede).
  bool uygun = true;

  final List<Oy> oylar = [];
  IzDurum kararDurum = IzDurum.taraniyor;
  String? ogrenciNo;
  double skor = 0;

  /// Kesinleşti (ya da hoca elle onayladı); artık tanıma denenmez.
  bool kilitli = false;
  bool elle = false;

  /// Bu karede başka bir iz aynı öğrenciyi daha güçlü sahiplendi.
  bool cakisma = false;

  int sonTarama = -1000;

  /// Bu izden çıkarılan son vektör ve oy: hoca onaylarsa öğrenme için saklanır; teşhiste gösterilir.
  List<double>? sonVektor;
  Oy? sonOy;

  bool get canli => gorulmeyen == 0;

  void oyEkle(Oy oy, KararAyari a, int kare, {List<double>? vektor}) {
    sonTarama = kare;
    sonOy = oy;
    if (vektor != null) sonVektor = vektor;
    if (kilitli) return;
    oylar.add(oy);
    if (oylar.length > 8) oylar.removeAt(0);
    final (d, no, s) = karar(oylar, a);
    kararDurum = d;
    ogrenciNo = no;
    skor = s;
    if (d == IzDurum.kesin) kilitli = true;
  }

  void elleOnayla(String no) {
    ogrenciNo = no;
    kararDurum = IzDurum.kesin;
    kilitli = true;
    elle = true;
  }

  /// Ekranda görünecek durum.
  IzDurum get gorunen {
    if (cakisma) return IzDurum.bilinmiyor;
    if (kilitli) return IzDurum.kesin;
    if (!uygun && oylar.isEmpty) return IzDurum.uzak;
    return kararDurum;
  }
}

/// ML Kit'in takip numarası küçük hareketlerde sıfırlanabildiği için kendi takipçimiz:
/// önce aynı ML Kit numarası, sonra kutu örtüşmesi (IoU), sonra yakınlık + benzer boyut.
class IzTakipci {
  IzTakipci({this.kayipSiniri = 10});

  /// Bir iz bu kadar kare görünmezse silinir (~0,6 sn).
  final int kayipSiniri;

  final List<Iz> izler = [];
  int _sonId = 0;
  int kare = 0;

  Iterable<Iz> get canlilar => izler.where((i) => i.canli);

  void guncelle(List<IzGirdisi> yuzler) {
    kare++;
    final adaylar = <(double, Iz, int)>[];
    for (final iz in izler) {
      for (var j = 0; j < yuzler.length; j++) {
        final s = _benzerlik(iz, yuzler[j]);
        if (s > 0) adaylar.add((s, iz, j));
      }
    }
    adaylar.sort((a, b) => b.$1.compareTo(a.$1));

    final eslesenIz = <Iz>{};
    final eslesenYuz = <int>{};
    for (final (_, iz, j) in adaylar) {
      if (eslesenIz.contains(iz) || eslesenYuz.contains(j)) continue;
      eslesenIz.add(iz);
      eslesenYuz.add(j);
      final y = yuzler[j];
      iz
        ..kutu = Rect.lerp(iz.kutu, y.kutu, 0.7)!
        ..hamKutu = y.kutu
        ..mlkitId = y.mlkitId ?? iz.mlkitId
        ..yaw = y.yaw
        ..gorulmeyen = 0;
    }
    for (final iz in izler) {
      if (!eslesenIz.contains(iz)) iz.gorulmeyen++;
    }
    izler.removeWhere((i) => i.gorulmeyen > kayipSiniri);
    for (var j = 0; j < yuzler.length; j++) {
      if (eslesenYuz.contains(j)) continue;
      final y = yuzler[j];
      izler.add(Iz(++_sonId, y.kutu, y.mlkitId, y.yaw));
    }
  }

  static double _benzerlik(Iz iz, IzGirdisi y) {
    if (y.mlkitId != null && y.mlkitId == iz.mlkitId) return 2; // ML Kit aynı kişi diyor
    final a = iz.hamKutu, b = y.kutu;
    final kesisim = a.intersect(b);
    final io = (kesisim.width > 0 && kesisim.height > 0)
        ? (kesisim.width * kesisim.height) / (a.width * a.height + b.width * b.height - kesisim.width * kesisim.height)
        : 0.0;
    if (io >= 0.25) return io;
    // Hızlı harekette örtüşme kalmayabilir: merkezler yakın ve boyutlar benzerse yine aynı iz.
    final oran = b.width / a.width;
    if (oran < 0.6 || oran > 1.6) return 0;
    final mesafe = (a.center - b.center).distance;
    final sinir = 0.75 * math.max(a.width, b.width);
    if (mesafe >= sinir) return 0;
    return 0.2 * (1 - mesafe / sinir);
  }

  /// Bu karede tanıması yapılacak izler. Ayrıca her canlı izin [Iz.uygun] bilgisini günceller.
  List<Iz> taranacaklar({required int enFazla, required double minGenislik, required double maxYaw, int aralik = 2}) {
    final l = <Iz>[];
    for (final iz in canlilar) {
      iz.uygun = iz.hamKutu.width >= minGenislik && iz.yaw.abs() <= maxYaw;
      if (!iz.kilitli && iz.uygun && kare - iz.sonTarama >= aralik) l.add(iz);
    }
    // Önce hiç oyu olmayanlar, sonra büyük (yakın) yüzler.
    l.sort((a, b) {
      final o = a.oylar.length.compareTo(b.oylar.length);
      if (o != 0) return o;
      return (b.hamKutu.width * b.hamKutu.height).compareTo(a.hamKutu.width * a.hamKutu.height);
    });
    return l.take(enFazla).toList();
  }

  /// Aynı öğrenci aynı anda iki görünen yüze verilmez: kilitli/elle olan, sonra kesin, sonra
  /// skoru yüksek olan kazanır; diğerleri "?" gösterilir.
  void tekillestir() {
    final sahip = <String, Iz>{};
    for (final iz in izler) {
      iz.cakisma = false;
    }
    final sirali = canlilar
        .where((i) => i.ogrenciNo != null && (i.kilitli || i.kararDurum == IzDurum.tahmin))
        .toList()
      ..sort((a, b) {
        int r(Iz i) => (i.elle ? 4 : 0) + (i.kilitli ? 2 : 0);
        final x = r(b).compareTo(r(a));
        return x != 0 ? x : b.skor.compareTo(a.skor);
      });
    for (final iz in sirali) {
      final no = iz.ogrenciNo!;
      if (sahip.containsKey(no)) {
        iz.cakisma = true;
      } else {
        sahip[no] = iz;
      }
    }
  }
}
