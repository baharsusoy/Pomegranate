import 'dart:math' as math;
import 'dart:ui';

import '../models/models.dart';
import 'face_service.dart';

/// Gezici taramada bir yüzün (izin) ekranda nasıl göründüğü.
enum IzDurum {
  /// Henüz tanınmaya çalışılmadı / ilk oylar bekleniyor -> beyaz kutu.
  taraniyor,

  /// Çok küçük ya da çok yana dönük; tanıma denenmiyor -> soluk kutu, "yaklaş".
  uzak,

  /// Kimseye benzemiyor -> kırmızı kutu, "?".
  bilinmiyor,

  /// Bir öğrenciye benziyor ama emin değil -> turuncu kutu, "Ad Soyad?".
  tahmin,

  /// Emin -> yeşil kutu, "Ad Soyad". Yoklamaya VAR yazılır.
  kesin,
}

/// Bir öğrencinin kendi vektörleri içindeki bozuk/aykırı kareleri eler.
/// 3+ vektörü olan kayıtlarda, diğer kendi vektörlerinin hiçbiriyle en az [minKendiBenzerlik]
/// benzeşmeyen kare (ör. odaklanmamış ilk kayıt karesi) atılır; hiçbir zaman tüm liste boşaltılmaz.
List<List<double>> aykiriVektorleriEle(List<List<double>> vektorler, {double minKendiBenzerlik = 0.55}) {
  if (vektorler.length < 3) return vektorler;
  final temiz = <List<double>>[];
  for (var i = 0; i < vektorler.length; i++) {
    var enIyi = -1.0;
    for (var j = 0; j < vektorler.length; j++) {
      if (i == j) continue;
      final s = FaceService.kosinus(vektorler[i], vektorler[j]);
      if (s > enIyi) enIyi = s;
    }
    if (enIyi >= minKendiBenzerlik) temiz.add(vektorler[i]);
  }
  return temiz.isEmpty ? vektorler : temiz;
}

/// Yeni bir kayıt karesinin, aynı oturumda daha önce alınan karelerle tutarlı olup olmadığını döner.
bool kayitVektorTutarliMi(List<double> yeni, List<List<double>> mevcutlar, {double minBenzerlik = 0.55}) {
  if (mevcutlar.isEmpty) return true;
  var enIyi = -1.0;
  for (final v in mevcutlar) {
    final s = FaceService.kosinus(yeni, v);
    if (s > enIyi) enIyi = s;
  }
  return enIyi >= minBenzerlik;
}

/// Bir öğrencinin önceden çözülmüş yüz vektörleri (her karede JSON çözmemek için).
class AdayVektor {
  AdayVektor(this.ogrenci, this.vektorler);

  final Ogrenci ogrenci;
  final List<List<double>> vektorler;

  /// [ogrenilen]: öğrenci no -> telefonda saklanan ek vektörler (hoca onayından).
  static List<AdayVektor> hazirla(List<Ogrenci> ogrenciler, {Map<String, List<List<double>>> ogrenilen = const {}}) => [
        for (final o in ogrenciler)
          if ([...aykiriVektorleriEle(o.vektor?.vektorler ?? const []), ...?ogrenilen[o.ogrenciNo]] case final v
              when v.isNotEmpty)
            AdayVektor(o, v),
      ];
}

/// Galeri ölçekli hızlı eşleştirici.
/// MobileFaceNet vektörleri dar bir konide yığıldığı için (>=12 öğrencide) galeri ortalaması
/// büzülme katsayısıyla (n / (n + 15)) çıkarılıp yeniden normalize edilir; bu işlem yeniden kayıt
/// gerektirmeden sınıflar arası yanlış benzerliği düşürür.
class GaleriIndeksi {
  GaleriIndeksi(List<AdayVektor> adaylar, {this.minMerkezlemeOgrenci = 12}) : _adaylar = List.of(adaylar) {
    _yenidenKur();
  }

  final int minMerkezlemeOgrenci;
  final List<AdayVektor> _adaylar;

  List<double>? _ortalama;
  double _alfa = 0;
  List<AdayVektor> _aktif = const [];

  bool get isEmpty => _adaylar.isEmpty;
  bool get isNotEmpty => _adaylar.isNotEmpty;
  int get ogrenciSayisi => _adaylar.length;
  double get merkezlemeKatsayisi => _alfa;

  void _yenidenKur() {
    final n = _adaylar.length;
    if (n < minMerkezlemeOgrenci) {
      _ortalama = null;
      _alfa = 0;
      _aktif = _adaylar;
      return;
    }
    final dim = _adaylar.first.vektorler.first.length;
    final toplam = List<double>.filled(dim, 0);
    var sayilan = 0;
    for (final a in _adaylar) {
      final merkez = _ortalamaBirim(a.vektorler, dim);
      if (merkez == null) continue;
      for (var i = 0; i < dim; i++) {
        toplam[i] += merkez[i];
      }
      sayilan++;
    }
    if (sayilan < minMerkezlemeOgrenci) {
      _ortalama = null;
      _alfa = 0;
      _aktif = _adaylar;
      return;
    }
    final inv = 1.0 / sayilan;
    final ort = List<double>.generate(dim, (i) => toplam[i] * inv, growable: false);
    final alfa = sayilan / (sayilan + 15.0);
    _ortalama = ort;
    _alfa = alfa;
    _aktif = [
      for (final a in _adaylar)
        AdayVektor(
          a.ogrenci,
          [for (final v in a.vektorler) _merkezle(v, ort, alfa)],
        ),
    ];
  }

  /// Hoca elle onayladığında öğrenilen vektörü canlı indekse ekler.
  void ogrenilenEkle(Ogrenci ogrenci, List<double> vektor) {
    final i = _adaylar.indexWhere((a) => a.ogrenci.ogrenciNo == ogrenci.ogrenciNo);
    if (i >= 0) {
      _adaylar[i].vektorler.add(vektor);
    } else {
      _adaylar.add(AdayVektor(ogrenci, [vektor]));
    }
    _yenidenKur();
  }

  Oy oyVer(List<double> emb) {
    final ort = _ortalama;
    final q = (ort != null && _alfa > 0 && emb.length == ort.length) ? _merkezle(emb, ort, _alfa) : emb;
    return _oyVerIc(q, _aktif);
  }

  static List<double>? _ortalamaBirim(List<List<double>> vektorler, int dim) {
    final t = List<double>.filled(dim, 0);
    var n = 0;
    for (final v in vektorler) {
      if (v.length != dim) continue;
      for (var i = 0; i < dim; i++) {
        t[i] += v[i];
      }
      n++;
    }
    if (n == 0) return null;
    return FaceService.normalize(t);
  }

  static List<double> _merkezle(List<double> v, List<double> ort, double alfa) {
    if (v.length != ort.length) return v;
    final c = List<double>.generate(v.length, (i) => v[i] - alfa * ort[i], growable: false);
    return FaceService.normalize(c);
  }
}

/// Tek bir karedeki tek bir tanıma denemesinin sonucu.
class Oy {
  const Oy(this.ogrenciNo, this.skor, this.ikinciSkor);

  /// En benzeyen öğrenci (aday yoksa null).
  final String? ogrenciNo;

  /// En iyi benzerlik ve en iyi ikinci öğrencinin benzerliği.
  final double skor, ikinciSkor;

  double get fark => skor - ikinciSkor;
}

/// Vektörü bütün adaylarla karşılaştırır; en iyi öğrenciyi ve ondan sonraki
/// en iyi (başka) öğrencinin skorunu döner.
Oy oyVer(List<double> emb, List<AdayVektor> adaylar) => _oyVerIc(emb, adaylar);

Oy _oyVerIc(List<double> emb, List<AdayVektor> adaylar) {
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
    this.tutarliAltFark = 0.05,
    this.gerekliOy = 3,
    this.pencere = 5,
    this.tutarlilik = true,
    this.kucukYuzSiniri = 72,
    this.kucukGerekliOy = 4,
    this.hizliSkorFark = 0.08,
    this.hizliMarj = 0.14,
  });

  /// Ayarlar'daki eşik: bu ve üstü "güçlü" oy.
  final double yuksek;

  /// Bunun altı kimseye benzemiyor sayılır.
  final double dusuk;

  /// Güçlü oy için 1. öğrencinin 2. öğrenciden en az bu kadar önde olması gerekir.
  final double marj;

  /// Tutarlılık kuralı: aynı öğrenci [tutarliAlt] üstünde ve 2. adaydan en az bu kadar
  /// önde, son oyların en az [gerekliOy]'unda çıkıyorsa ve başka öğrenci araya girmiyorsa -> kesin.
  final double tutarliMarj;
  final double tutarliAltFark;
  double get tutarliAlt => yuksek - tutarliAltFark;

  /// Son [pencere] oyun en az bu kadarı aynı öğrenciye güçlü oy olmalı -> kesin.
  final int gerekliOy;
  final int pencere;

  /// Tutarlılık ve hızlı onay kuralları uygulansın mı. Küçük yüzlerde kapalı.
  final bool tutarlilik;

  /// Bundan dar (piksel, dik görüntüde) yüzler "küçük" sayılır.
  final double kucukYuzSiniri;
  final int kucukGerekliOy;

  /// Yakın ve net yüzlerde art arda 2 çok güçlü oy (`yuksek + hizliSkorFark` ve `fark >= hizliMarj`)
  /// geldiğinde 3. kareyi beklemeden kesinleştirmek için.
  final double hizliSkorFark;
  final double hizliMarj;

  KararAyari yuzIcin(double genislik) => genislik >= kucukYuzSiniri
      ? this
      : KararAyari(
          yuksek: yuksek,
          dusuk: dusuk,
          marj: marj,
          tutarliMarj: tutarliMarj,
          tutarliAltFark: tutarliAltFark,
          gerekliOy: kucukGerekliOy,
          pencere: pencere,
          tutarlilik: false,
          kucukYuzSiniri: kucukYuzSiniri,
          kucukGerekliOy: kucukGerekliOy,
          hizliSkorFark: hizliSkorFark,
          hizliMarj: hizliMarj,
        );

  factory KararAyari.esiktan(double esik) => KararAyari(yuksek: esik, dusuk: esik - 0.12);
}

/// Oylardan durum çıkarır: (durum, öğrenciNo, skor).
(IzDurum, String?, double) karar(List<Oy> oylar, KararAyari a) {
  if (oylar.isEmpty) return (IzDurum.taraniyor, null, 0);
  final son = oylar.length > a.pencere ? oylar.sublist(oylar.length - a.pencere) : oylar;

  // Hızlı onay: yakın ve net yüzde art arda 2 çok güçlü oy varsa 3. kareyi bekletme.
  if (a.tutarlilik && son.length >= 2) {
    final a1 = son[son.length - 2], a2 = son.last;
    final hizliEsik = a.yuksek + a.hizliSkorFark;
    if (a2.ogrenciNo != null &&
        a1.ogrenciNo == a2.ogrenciNo &&
        a1.skor >= hizliEsik &&
        a2.skor >= hizliEsik &&
        a1.fark >= a.hizliMarj &&
        a2.fark >= a.hizliMarj) {
      return (IzDurum.kesin, a2.ogrenciNo, math.max(a1.skor, a2.skor));
    }
  }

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
  for (final o in a.tutarlilik ? son : const <Oy>[]) {
    final no = o.ogrenciNo;
    if (no != null && o.skor >= a.tutarliAlt && o.fark >= a.tutarliMarj) tutarli[no] = (tutarli[no] ?? 0) + 1;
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

  final maks = son.map((o) => o.skor).reduce(math.max);
  if (son.length >= 2) return (IzDurum.bilinmiyor, null, maks);
  return (IzDurum.taraniyor, null, maks);
}

/// Kamera zoom'u: [istenen] seviyeyi kameranın desteklediği aralığa sabitler.
double zoomSeviyesi(double istenen, double min, double max) => istenen.clamp(min, math.max(min, max)).toDouble();

/// Takipçiye verilen bir karedeki tek yüz.
class IzGirdisi {
  const IzGirdisi(this.kutu, this.mlkitId, this.yaw, {this.roll = 0});

  final Rect kutu;
  final int? mlkitId;
  final double yaw;
  final double roll;
}

/// Kareler boyunca izlenen tek bir yüz.
class Iz {
  Iz(this.id, this.kutu, this.mlkitId, this.yaw, {this.roll = 0}) : hamKutu = kutu;

  final int id;
  Rect kutu, hamKutu;
  int? mlkitId;
  double yaw;
  double roll;

  int gorulmeyen = 0;
  bool uygun = true;

  final List<Oy> oylar = [];
  final List<List<double>> _havuz = [];
  IzDurum kararDurum = IzDurum.taraniyor;
  String? ogrenciNo;
  double skor = 0;

  bool kilitli = false;
  bool elle = false;
  bool supheli = false;
  int ret = 0;
  int? sonDogrulamaMs;

  static const dogrulamaRetSiniri = 2;
  static const _havuzBoyutu = 4;

  bool cakisma = false;
  int sonTarama = -1000;

  List<double>? sonVektor;
  Oy? sonOy;
  double? sonKeskinlik;

  bool get canli => gorulmeyen == 0;

  /// Aynı izdeki son temiz kare vektörlerinin L2-normalize ortalamasını döner.
  /// Ani yüz değişiminde (önceki kareyle kosinüs < 0.50) havuz sıfırlanır ki iki kişi karışmasın.
  List<double> havuzVektor(List<double> yeni) {
    if (_havuz.isNotEmpty && FaceService.kosinus(_havuz.last, yeni) < 0.50) {
      _havuz.clear();
    }
    _havuz.add(yeni);
    if (_havuz.length > _havuzBoyutu) _havuz.removeAt(0);
    if (_havuz.length == 1) return yeni;
    final dim = yeni.length;
    final top = List<double>.filled(dim, 0);
    for (final v in _havuz) {
      if (v.length != dim) continue;
      for (var i = 0; i < dim; i++) {
        top[i] += v[i];
      }
    }
    return FaceService.normalize(top);
  }

  void oyEkle(Oy oy, KararAyari a, int kare, {List<double>? vektor}) {
    sonTarama = kare;
    sonOy = oy;
    if (vektor != null) sonVektor = vektor;
    supheli = false;
    if (kilitli) {
      if (!elle) _dogrula(oy, a);
      return;
    }
    oylar.add(oy);
    if (oylar.length > 8) oylar.removeAt(0);
    final (d, no, s) = karar(oylar, a.yuzIcin(hamKutu.width));
    kararDurum = d;
    ogrenciNo = no;
    skor = s;
    if (d == IzDurum.kesin) kilitli = true;
  }

  void bulanikKare(int kare, double keskinlik) {
    sonTarama = kare;
    sonKeskinlik = keskinlik;
  }

  void _dogrula(Oy oy, KararAyari a) {
    if (oy.ogrenciNo == ogrenciNo && oy.skor >= a.dusuk) {
      ret = 0;
      return;
    }
    ret++;
    if (ret >= dogrulamaRetSiniri) _kilidiAc();
  }

  void _kilidiAc() {
    kilitli = false;
    oylar.clear();
    _havuz.clear();
    kararDurum = IzDurum.taraniyor;
    ogrenciNo = null;
    skor = 0;
    ret = 0;
    supheli = false;
    sonDogrulamaMs = null;
  }

  void elleOnayla(String no) {
    ogrenciNo = no;
    kararDurum = IzDurum.kesin;
    kilitli = true;
    elle = true;
    supheli = false;
    ret = 0;
  }

  IzDurum get gorunen {
    if (cakisma) return IzDurum.bilinmiyor;
    if (kilitli) return IzDurum.kesin;
    if (!uygun && oylar.isEmpty) return IzDurum.uzak;
    return kararDurum;
  }
}

/// Kareler arası yüz takipçisi: önce ML Kit numarası, sonra kutu örtüşmesi (IoU),
/// kısa kopmalarda yakınlık + benzer boyut.
class IzTakipci {
  IzTakipci({this.kayipSiniri = 10, this.kisaKopma = 2});

  final int kayipSiniri;
  final int kisaKopma;

  final List<Iz> izler = [];
  int _sonId = 0;
  int kare = 0;

  Iterable<Iz> get canlilar => izler.where((i) => i.canli);

  void guncelle(List<IzGirdisi> yuzler) {
    kare++;
    final adaylar = <(double, Iz, int)>[];
    for (final iz in izler) {
      for (var j = 0; j < yuzler.length; j++) {
        final s = _benzerlik(iz, yuzler[j], kisaKopma);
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
      final ayniNumara = y.mlkitId != null && y.mlkitId == iz.mlkitId;
      final numaraDegisti = y.mlkitId != null && iz.mlkitId != null && y.mlkitId != iz.mlkitId;
      final uzunKopma = iz.gorulmeyen > kisaKopma;
      if (numaraDegisti || (uzunKopma && !ayniNumara)) iz.supheli = true;
      iz
        ..kutu = Rect.lerp(iz.kutu, y.kutu, 0.7)!
        ..hamKutu = y.kutu
        ..mlkitId = y.mlkitId ?? iz.mlkitId
        ..yaw = y.yaw
        ..roll = y.roll
        ..gorulmeyen = 0;
    }
    for (final iz in izler) {
      if (!eslesenIz.contains(iz)) iz.gorulmeyen++;
    }
    izler.removeWhere((i) => i.gorulmeyen > kayipSiniri);
    for (var j = 0; j < yuzler.length; j++) {
      if (eslesenYuz.contains(j)) continue;
      final y = yuzler[j];
      izler.add(Iz(++_sonId, y.kutu, y.mlkitId, y.yaw, roll: y.roll));
    }
  }

  static double _benzerlik(Iz iz, IzGirdisi y, int kisaKopma) {
    if (y.mlkitId != null && y.mlkitId == iz.mlkitId) return 2;
    final uzunKopma = iz.gorulmeyen > kisaKopma;
    if (uzunKopma && iz.elle) return 0;
    final a = iz.hamKutu, b = y.kutu;
    final kesisim = a.intersect(b);
    final io = (kesisim.width > 0 && kesisim.height > 0)
        ? (kesisim.width * kesisim.height) / (a.width * a.height + b.width * b.height - kesisim.width * kesisim.height)
        : 0.0;
    if (io >= 0.25) return io;
    if (uzunKopma) return 0;
    final oran = b.width / a.width;
    if (oran < 0.6 || oran > 1.6) return 0;
    final mesafe = (a.center - b.center).distance;
    final sinir = 0.75 * math.max(a.width, b.width);
    if (mesafe >= sinir) return 0;
    return 0.2 * (1 - mesafe / sinir);
  }

  /// Bu karede tanıması yapılacak izler. Henüz 2 oya ulaşmamış yeni yüzler ardışık karelerde
  /// taranır (ilk tanıma süresini yarıya indirir); sonraki taramalar [aralik] ile seyrekleşir.
  List<Iz> taranacaklar({
    required int enFazla,
    required double minGenislik,
    required double maxYaw,
    int aralik = 2,
    int dogrulamaMs = 1000,
    int? zamanMs,
  }) {
    final simdi = zamanMs ?? DateTime.now().millisecondsSinceEpoch;
    final yeni = <Iz>[], dogrulanacak = <Iz>[];
    for (final iz in canlilar) {
      iz.uygun = iz.hamKutu.width >= minGenislik && iz.yaw.abs() <= maxYaw;
      if (!iz.kilitli) {
        final etkinAralik = iz.oylar.length < 2 ? math.min(aralik, 1) : aralik;
        if (iz.uygun && kare - iz.sonTarama >= etkinAralik) yeni.add(iz);
        continue;
      }
      if (iz.elle) continue;
      iz.sonDogrulamaMs ??= simdi;
      final zamani = iz.supheli || simdi - iz.sonDogrulamaMs! >= dogrulamaMs;
      if (zamani && iz.uygun && kare - iz.sonTarama >= aralik) dogrulanacak.add(iz);
    }
    yeni.sort((a, b) {
      final o = a.oylar.length.compareTo(b.oylar.length);
      if (o != 0) return o;
      return (b.hamKutu.width * b.hamKutu.height).compareTo(a.hamKutu.width * a.hamKutu.height);
    });
    dogrulanacak.sort((a, b) {
      if (a.supheli != b.supheli) return a.supheli ? -1 : 1;
      return a.sonDogrulamaMs!.compareTo(b.sonDogrulamaMs!);
    });
    final secilen = [...yeni, ...dogrulanacak].take(enFazla).toList();
    for (final iz in secilen) {
      if (iz.kilitli) iz.sonDogrulamaMs = simdi;
    }
    return secilen;
  }

  /// Aynı öğrenci aynı anda iki görünen yüze verilmez.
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
