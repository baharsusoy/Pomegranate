import 'package:pomegranate_mobile/api/api_client.dart';
import 'package:pomegranate_mobile/db/yerel_db.dart' show KayitliOgrenci;
import 'package:pomegranate_mobile/models/models.dart';

/// Testler için bellekte çalışan sunucu. Gerçek backend'in (db_bahar) kurallarını taklit eder:
/// ders sahipliği, 409'lar, derste tek açık oturum, kapalı oturuma +3 dk tolerans, derse kayıt
/// kontrolü (derse en az bir öğrenci kayıtlıysa).
class SahteSunucu {
  final hocalar = <int, Hoca>{
    1: Hoca(hocaId: 1, adSoyad: 'Ayşe Yılmaz', kullaniciAdi: 'ayse'),
    2: Hoca(hocaId: 2, adSoyad: 'Mehmet Kaya', kullaniciAdi: 'mehmet'),
  };
  final dersler = <int, _D>{};
  final ogrenciler = <int, Ogrenci>{};
  final kayitlar = <(int, int), int>{}; // (ders, ogrenci) → kayit_id
  final oturumlar = <int, _O>{};
  final yoklamalar = <int, _Y>{};
  var _id = 100;
  int _yeni() => ++_id;

  /// Yapılan istekler (sıra testleri için).
  final cagrilar = <String>[];

  int dersVer(String kod, String ad, {int? hoca = 1}) {
    final id = _yeni();
    dersler[id] = _D(id, kod, ad, hoca);
    return id;
  }

  int ogrenciVer(String no, String ad) {
    final id = _yeni();
    ogrenciler[id] = Ogrenci(ogrenciId: id, ogrenciNo: no, adSoyad: ad, yuzVeri: '{"v":1,"embeddings":[[1.0]]}');
    return id;
  }

  Ders _ders(_D d) {
    final h = d.hoca == null ? null : hocalar[d.hoca];
    return Ders(dersId: d.id, dersKodu: d.kod, dersAdi: d.ad, hocaId: d.hoca, hocaAdSoyad: h?.adSoyad, hocaKullaniciAdi: h?.kullaniciAdi);
  }
}

class _D {
  _D(this.id, this.kod, this.ad, this.hoca);
  final int id;
  final String kod, ad;
  int? hoca;
}

class _O {
  _O(this.id, this.ders, this.tarih, this.baslik, this.aciklama);
  final int id, ders;
  final String tarih;
  final String? baslik, aciklama;
  bool acik = true;
  DateTime olusturma = DateTime.now();
  DateTime? kapanis;
}

class _Y {
  _Y(this.id, this.oturum, this.ders, this.ogrenci, this.tarih, this.zaman);
  final int id, oturum, ders, ogrenci;
  final String tarih;
  final DateTime zaman;
}

ApiException _hata(int kod, String m) => ApiException(m, durumKodu: kod);

/// [SahteSunucu]'ya bağlı istemci. [hocaId]: token sahibi.
class SahteApi extends ApiClient {
  SahteApi(this.s, {this.hocaId = 1, this.admin = false}) : super('http://sahte', token: 't');
  final SahteSunucu s;
  final int hocaId;
  final bool admin;

  /// true: hiçbir istek sunucuya ulaşmaz.
  bool baglantiYok = false;

  /// true: her istek 401 döner.
  bool yetkisizMod = false;

  /// Bu isimdeki istek sunucuda yapılır ama cevabı kaybolur (bir kez).
  final cevapKaybolsun = <String>{};

  Future<T> _c<T>(String ad, T Function() f) async {
    if (baglantiYok) throw ApiException('bağlantı yok', baglanti: true);
    if (yetkisizMod) throw _hata(401, 'token süresi doldu');
    s.cagrilar.add(ad);
    final r = f();
    if (cevapKaybolsun.remove(ad)) throw ApiException('cevap kayboldu', baglanti: true);
    return r;
  }

  _D _dersErisim(int id) {
    final d = s.dersler[id];
    if (d == null) throw _hata(404, 'Ders bulunamadı');
    if (!admin && d.hoca != hocaId) throw _hata(403, 'Bu ders size ait değil');
    return d;
  }

  @override
  Future<Hoca> ben() => _c('ben', () => s.hocalar[hocaId]!);

  @override
  Future<List<Ders>> bostaDersler() => _c('bosta', () => [for (final d in s.dersler.values) if (d.hoca == null) s._ders(d)]);

  @override
  Future<List<Ders>> dersler() =>
      _c('dersler', () => [for (final d in s.dersler.values) if (admin || d.hoca == hocaId) s._ders(d)]);

  @override
  Future<Ders> dersEkle(String kod, String ad) => _c('dersEkle', () {
        if (s.dersler.values.any((d) => d.kod.toLowerCase() == kod.toLowerCase())) {
          throw _hata(409, 'Bu ders koduna ait bir ders zaten var: $kod');
        }
        return s._ders(s.dersler[s.dersVer(kod, ad, hoca: hocaId)]!);
      });

  @override
  Future<Ders> dersSahiplen(int dersId) => _c('claim', () {
        final d = s.dersler[dersId] ?? (throw _hata(404, 'yok'));
        if (d.hoca != null) throw _hata(409, 'Bu ders zaten bir öğretmene atanmış.');
        d.hoca = hocaId;
        return s._ders(d);
      });

  @override
  Future<int> dersSil(int dersId) => _c('dersSil', () {
        _dersErisim(dersId);
        final n = s.yoklamalar.values.where((y) => y.ders == dersId).length;
        s.yoklamalar.removeWhere((_, y) => y.ders == dersId);
        s.oturumlar.removeWhere((_, o) => o.ders == dersId);
        s.kayitlar.removeWhere((k, _) => k.$1 == dersId);
        s.dersler.remove(dersId);
        return n;
      });

  @override
  Future<List<Ogrenci>> ogrenciler() => _c('ogrenciler', () => s.ogrenciler.values.toList());

  Ogrenci _ogr(String no) => s.ogrenciler.values.where((o) => o.ogrenciNo == no).firstOrNull ?? (throw _hata(404, 'Öğrenci bulunamadı: $no'));

  @override
  Future<Ogrenci> ogrenci(String no) => _c('ogrenci', () => _ogr(no));

  @override
  Future<Ogrenci> ogrenciKaydet(String no, String adSoyad, String? yuzVeri) => _c('ogrenciKaydet', () {
        if (s.ogrenciler.values.any((o) => o.ogrenciNo == no)) throw _hata(409, 'Bu numaraya ait bir öğrenci zaten sistemde var: $no');
        final id = s._yeni();
        return s.ogrenciler[id] = Ogrenci(ogrenciId: id, ogrenciNo: no, adSoyad: adSoyad, yuzVeri: yuzVeri);
      });

  @override
  Future<Ogrenci> ogrenciGuncelle(String no, {String? adSoyad, String? yuzVeri}) => _c('ogrenciGuncelle', () {
        final o = _ogr(no);
        return s.ogrenciler[o.ogrenciId] =
            Ogrenci(ogrenciId: o.ogrenciId, ogrenciNo: no, adSoyad: adSoyad ?? o.adSoyad, yuzVeri: yuzVeri ?? o.yuzVeri);
      });

  @override
  Future<void> ogrenciSil(String no) => _c('ogrenciSil', () {
        if (!admin) throw _hata(403, 'Öğrenci silmeyi yalnızca yönetici yapabilir');
        final o = _ogr(no);
        s.ogrenciler.remove(o.ogrenciId);
        s.yoklamalar.removeWhere((_, y) => y.ogrenci == o.ogrenciId);
        s.kayitlar.removeWhere((k, _) => k.$2 == o.ogrenciId);
      });

  @override
  Future<List<KayitliOgrenci>> dersOgrencileri(int dersId) => _c('dersOgrencileri', () {
        _dersErisim(dersId);
        return [
          for (final e in s.kayitlar.entries)
            if (e.key.$1 == dersId) KayitliOgrenci(kayitId: e.value, ogrenciNo: s.ogrenciler[e.key.$2]!.ogrenciNo, kayitTarihi: '2026-12-01'),
        ];
      });

  @override
  Future<void> derseOgrenciEkle(int dersId, String ogrenciNo) => _c('derseEkle', () {
        _dersErisim(dersId);
        final o = _ogr(ogrenciNo);
        if (s.kayitlar.containsKey((dersId, o.ogrenciId))) throw _hata(409, 'Öğrenci zaten bu derse kayıtlı');
        s.kayitlar[(dersId, o.ogrenciId)] = s._yeni();
      });

  @override
  Future<void> derstenOgrenciCikar(int dersId, String ogrenciNo) => _c('derstenCikar', () {
        _dersErisim(dersId);
        final o = _ogr(ogrenciNo);
        if (s.kayitlar.remove((dersId, o.ogrenciId)) == null) throw _hata(404, 'Öğrenci bu derse kayıtlı değil');
      });

  OturumBilgi _ob(_O o) => OturumBilgi(
        oturumId: o.id,
        dersId: o.ders,
        tarih: o.tarih,
        acik: o.acik,
        baslik: o.baslik,
        aciklama: o.aciklama,
        olusturmaZamani: isoZamanOfsetli(o.olusturma),
        kapanisZamani: o.kapanis == null ? null : isoZamanOfsetli(o.kapanis!),
      );

  @override
  Future<List<OturumBilgi>> oturumlar(int dersId) => _c('oturumlar', () {
        _dersErisim(dersId);
        return [for (final o in s.oturumlar.values) if (o.ders == dersId) _ob(o)];
      });

  @override
  Future<OturumBilgi?> aktifOturum(int dersId) => _c('aktifOturum', () {
        _dersErisim(dersId);
        final o = s.oturumlar.values.where((o) => o.ders == dersId && o.acik).firstOrNull;
        return o == null ? null : _ob(o);
      });

  @override
  Future<OturumBilgi> oturumAc(int dersId, String tarih, {String? baslik, String? aciklama}) => _c('oturumAc', () {
        _dersErisim(dersId);
        if (s.oturumlar.values.any((o) => o.ders == dersId && o.acik)) throw _hata(409, 'Bu derste zaten açık bir yoklama oturumu bulunuyor');
        final id = s._yeni();
        return _ob(s.oturumlar[id] = _O(id, dersId, tarih, baslik, aciklama));
      });

  _O _oturumErisim(int id) {
    final o = s.oturumlar[id] ?? (throw _hata(404, 'Oturum bulunamadı'));
    _dersErisim(o.ders);
    return o;
  }

  @override
  Future<void> oturumKapat(int oturumId) => _c('oturumKapat', () {
        final o = _oturumErisim(oturumId);
        if (o.acik) {
          o.acik = false;
          o.kapanis = DateTime.now();
        }
      });

  @override
  Future<void> oturumYenidenAc(int oturumId) => _c('oturumYenidenAc', () {
        final o = _oturumErisim(oturumId);
        if (s.oturumlar.values.any((x) => x.ders == o.ders && x.acik && x.id != oturumId)) {
          throw _hata(409, 'Bu derste zaten başka bir açık yoklama oturumu bulunuyor.');
        }
        o.acik = true;
        o.kapanis = null;
      });

  @override
  Future<Map<String, (String, String)>> oturumaTopluYoklama(int oturumId, List<(String, DateTime)> kayitlar) =>
      _c('bulkScan', () {
        final o = _oturumErisim(oturumId);
        final kayitli = {for (final k in s.kayitlar.keys) if (k.$1 == o.ders) k.$2};
        final r = <String, (String, String)>{};
        for (final (no, zaman) in kayitlar) {
          final ogr = s.ogrenciler.values.where((x) => x.ogrenciNo == no).firstOrNull;
          if (ogr == null) {
            r[no] = ('not_found', 'Öğrenci bulunamadı.');
          } else if (!o.acik && zaman.isAfter(o.kapanis!.add(const Duration(minutes: 3)))) {
            r[no] = ('session_closed', 'Çekim zamanı oturum kapanış zamanından sonra.');
          } else if (kayitli.isNotEmpty && !kayitli.contains(ogr.ogrenciId)) {
            r[no] = ('not_enrolled', 'Öğrenci bu derse kayıtlı değil.');
          } else if (s.yoklamalar.values.any((y) => y.oturum == oturumId && y.ogrenci == ogr.ogrenciId)) {
            r[no] = ('already_present', 'Öğrenci bu oturumda zaten kayıtlı.');
          } else {
            final id = s._yeni();
            s.yoklamalar[id] = _Y(id, oturumId, o.ders, ogr.ogrenciId, o.tarih, zaman);
            r[no] = ('added', 'Yoklama eklendi.');
          }
        }
        return r;
      });

  YoklamaKaydi _yk(_Y y) {
    final o = s.ogrenciler[y.ogrenci]!;
    final d = s.dersler[y.ders]!;
    final t = s.oturumlar[y.oturum]!;
    return YoklamaKaydi(
      yoklamaId: y.id,
      ogrenciId: o.ogrenciId,
      ogrenciNo: o.ogrenciNo,
      adSoyad: o.adSoyad,
      dersId: d.id,
      dersKodu: d.kod,
      dersAdi: d.ad,
      tarih: DateTime.parse(y.tarih),
      oturumId: y.oturum,
      oturumBaslik: t.baslik,
      kayitZamani: y.zaman,
      kaynak: 'CANLI',
    );
  }

  @override
  Future<List<YoklamaKaydi>> oturumYoklamasi(int oturumId) => _c('oturumYoklamasi', () {
        _oturumErisim(oturumId);
        return [for (final y in s.yoklamalar.values) if (y.oturum == oturumId) _yk(y)];
      });

  @override
  Future<List<YoklamaKaydi>> dersGecmisi(int dersId) => _c('dersGecmisi', () {
        _dersErisim(dersId);
        return [for (final y in s.yoklamalar.values) if (y.ders == dersId) _yk(y)];
      });

  @override
  Future<void> yoklamaSil(int yoklamaId) => _c('yoklamaSil', () {
        final y = s.yoklamalar[yoklamaId] ?? (throw _hata(404, 'Yoklama bulunamadı'));
        _dersErisim(y.ders);
        s.yoklamalar.remove(yoklamaId);
      });
}
