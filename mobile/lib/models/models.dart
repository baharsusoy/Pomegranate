import 'dart:convert';

class Ders {
  Ders({required this.dersId, required this.dersKodu, required this.dersAdi, this.hocaId, this.hocaAdSoyad, this.hocaKullaniciAdi});

  /// Sunucudaki ders için pozitif; telefonda oluşturulup henüz gönderilmemiş derste negatif.
  final int dersId;
  final String dersKodu;
  final String dersAdi;

  /// Dersin sahibi (sahipsiz derste null).
  final int? hocaId;
  final String? hocaAdSoyad, hocaKullaniciAdi;

  /// Telefonda oluşturuldu, sunucuya henüz gitmedi.
  bool get yerel => dersId < 0;

  factory Ders.fromJson(Map<String, dynamic> j) => Ders(
        dersId: (j['dersId'] as num).toInt(),
        dersKodu: (j['dersKodu'] ?? '') as String,
        dersAdi: (j['dersAdi'] ?? '') as String,
        hocaId: (j['hocaId'] as num?)?.toInt(),
        hocaAdSoyad: j['hocaAdSoyad'] as String?,
        hocaKullaniciAdi: j['hocaKullaniciAdi'] as String?,
      );

  /// Kart üzerindeki iki harflik kısaltma: "Yazılım Mühendisliği" → "YM".
  String get kisa => basHarfler(dersAdi);
}

class Ogrenci {
  Ogrenci({required this.ogrenciId, required this.ogrenciNo, required this.adSoyad, this.yuzVeri});

  /// Sunucudaki öğrenci için pozitif; telefonda kaydedilip henüz gönderilmemişse negatif.
  final int ogrenciId;
  final String ogrenciNo;
  final String adSoyad;

  bool get yerel => ogrenciId < 0;

  /// Backend'deki `ogrenciYuzVeri` (TEXT). İçinde [YuzVektoru] JSON'u durur.
  final String? yuzVeri;

  bool get yuzKayitli => (yuzVeri ?? '').trim().isNotEmpty;

  factory Ogrenci.fromJson(Map<String, dynamic> j) => Ogrenci(
        ogrenciId: (j['ogrenciId'] as num).toInt(),
        ogrenciNo: (j['ogrenciNo'] ?? '') as String,
        adSoyad: (j['ogrenciAdSoyad'] ?? '') as String,
        yuzVeri: j['ogrenciYuzVeri'] as String?,
      );

  /// Telefondaki önbellek için (backend ile aynı alan adları).
  Map<String, dynamic> toJson() => {
        'ogrenciId': ogrenciId,
        'ogrenciNo': ogrenciNo,
        'ogrenciAdSoyad': adSoyad,
        'ogrenciYuzVeri': yuzVeri,
      };

  String get bas => basHarfler(adSoyad);

  YuzVektoru? get vektor => YuzVektoru.tryParse(yuzVeri);
}

/// Bir öğrencinin bir gün bir dersteki yoklaması (ekranlarda öğrenci/gün başına tek satır).
/// Sunucudan gelirken (`formatYoklamaSatirlari`) her satır tek bir oturumdaki yoklamadır.
class YoklamaKaydi {
  YoklamaKaydi({
    required this.yoklamaId,
    required this.ogrenciId,
    required this.ogrenciNo,
    required this.adSoyad,
    required this.dersId,
    required this.dersKodu,
    required this.dersAdi,
    required this.tarih,
    this.oturumId,
    this.oturumBaslik,
    this.kayitZamani,
    this.kaynak,
    this.oturumlar = const [],
    this.bekliyor = false,
  });

  /// Sunucudaki kayıtta pozitif; telefonda alınmış kayıtta negatif.
  final int yoklamaId, ogrenciId, dersId;
  final String ogrenciNo, adSoyad, dersKodu, dersAdi;
  final DateTime tarih;
  final int? oturumId;
  final String? oturumBaslik, kaynak;
  final DateTime? kayitZamani;

  /// O gün görüldüğü oturumların başlıkları (Başta / Ortada / Sonda…).
  final List<String> oturumlar;

  /// Telefonda alındı, sunucuya henüz gitmedi.
  final bool bekliyor;

  bool get yerel => yoklamaId < 0;

  factory YoklamaKaydi.fromJson(Map<String, dynamic> j) => YoklamaKaydi(
        yoklamaId: (j['yoklamaId'] as num).toInt(),
        ogrenciId: (j['ogrenciId'] as num).toInt(),
        ogrenciNo: (j['ogrenciNo'] ?? '') as String,
        adSoyad: (j['adSoyad'] ?? j['ogrenciAdSoyad'] ?? '') as String,
        dersId: (j['dersId'] as num).toInt(),
        dersKodu: (j['dersKodu'] ?? '') as String,
        dersAdi: (j['dersAdi'] ?? '') as String,
        tarih: DateTime.parse(j['tarih'] as String),
        oturumId: (j['oturumId'] as num?)?.toInt(),
        oturumBaslik: j['oturumBaslik'] as String?,
        kayitZamani: DateTime.tryParse((j['kayitZamani'] ?? '').toString()),
        kaynak: j['kaynak'] as String?,
      );

  String get bas => basHarfler(adSoyad);
}

/// Öğretmen hesabı (sunucudaki `hocalar`; şifre hiçbir zaman telefona gelmez).
class Hoca {
  Hoca({
    required this.hocaId,
    required this.adSoyad,
    required this.kullaniciAdi,
    this.email,
    this.rol = 'HOCA',
    this.aktif = true,
    this.olusturmaZamani,
    this.guncellemeZamani,
    this.sonGirisZamani,
  });

  final int hocaId;
  final String adSoyad, kullaniciAdi;
  final String? email;

  /// HOCA ya da ADMIN.
  final String rol;
  final bool aktif;
  final String? olusturmaZamani, guncellemeZamani, sonGirisZamani;

  bool get admin => rol == 'ADMIN';

  factory Hoca.fromJson(Map<String, dynamic> j) => Hoca(
        hocaId: (j['hocaId'] as num).toInt(),
        adSoyad: (j['adSoyad'] ?? '').toString(),
        kullaniciAdi: (j['kullaniciAdi'] ?? '').toString(),
        email: j['email'] as String?,
        rol: (j['rol'] ?? 'HOCA').toString(),
        aktif: j['aktif'] != false,
        olusturmaZamani: j['olusturmaZamani'] as String?,
        guncellemeZamani: j['guncellemeZamani'] as String?,
        sonGirisZamani: j['sonGirisZamani'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'hocaId': hocaId,
        'adSoyad': adSoyad,
        'kullaniciAdi': kullaniciAdi,
        'email': email,
        'rol': rol,
        'aktif': aktif,
        'olusturmaZamani': olusturmaZamani,
        'guncellemeZamani': guncellemeZamani,
        'sonGirisZamani': sonGirisZamani,
      };

  /// Telefondaki `hocalar` satırı.
  Map<String, Object?> satir() => {
        'hoca_id': hocaId,
        'ad_soyad': adSoyad,
        'kullanici_adi': kullaniciAdi,
        'email': email,
        'rol': rol == 'ADMIN' ? 'ADMIN' : 'HOCA',
        'aktif': aktif ? 1 : 0,
        'olusturma_zamani': olusturmaZamani,
        'guncelleme_zamani': guncellemeZamani,
        'son_giris_zamani': sonGirisZamani,
      };

  static Hoca satirdan(Map<String, Object?> r) => Hoca(
        hocaId: r['hoca_id'] as int,
        adSoyad: r['ad_soyad'] as String,
        kullaniciAdi: r['kullanici_adi'] as String,
        email: r['email'] as String?,
        rol: r['rol'] as String,
        aktif: (r['aktif'] as int) == 1,
        olusturmaZamani: r['olusturma_zamani'] as String?,
        guncellemeZamani: r['guncelleme_zamani'] as String?,
        sonGirisZamani: r['son_giris_zamani'] as String?,
      );
}

enum TaramaDurumu { success, ignored }

class TaramaSonucu {
  TaramaSonucu(this.durum, this.mesaj, {this.ad});
  final TaramaDurumu durum;
  final String mesaj;
  final String? ad;
}

/// Yüz verisi: L2-normalize edilmiş embedding'ler (yeni kayıtlarda 1 düz kare; eski kayıtlarda 3 açı olabilir).
/// Backend'e `yuzFotoBase64` alanında bu JSON gönderilir; ham fotoğraf yok.
class YuzVektoru {
  YuzVektoru(this.vektorler);

  final List<List<double>> vektorler;

  String toJsonString() => jsonEncode({'v': 1, 'embeddings': vektorler});

  static YuzVektoru? tryParse(String? s) {
    if (s == null || s.trim().isEmpty) return null;
    try {
      final j = jsonDecode(s);
      if (j is Map && j['embeddings'] is List) {
        final list = (j['embeddings'] as List)
            .map((e) => (e as List).map((x) => (x as num).toDouble()).toList())
            .where((e) => e.isNotEmpty)
            .toList();
        return list.isEmpty ? null : YuzVektoru(list);
      }
    } catch (_) {}
    return null;
  }
}

String basHarfler(String ad) {
  final p = ad.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  if (p.isEmpty) return '?';
  if (p.length == 1) return trUpper(p.first.characters2(2));
  return trUpper(p.first.characters2(1) + p.last.characters2(1));
}

/// Türkçe büyük harf: i → İ, ı → I.
String trUpper(String s) => s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

extension on String {
  String characters2(int n) => length <= n ? this : substring(0, n);
}

const _aylar = ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'];
const _aylarUzun = ['Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
const _gunler = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];

String ayKisa(DateTime d) => _aylar[d.month - 1];
String tarihUzun(DateTime d) => '${d.day} ${_aylarUzun[d.month - 1]} ${d.year}, ${_gunler[d.weekday - 1]}';
String tarihOrta(DateTime d) => '${d.day} ${_aylarUzun[d.month - 1]}';
/// Yoklama oturumu (sunucudaki `yoklama_oturumlari`). Bir derste aynı anda en fazla bir açık oturum olur.
class OturumBilgi {
  const OturumBilgi({
    required this.oturumId,
    required this.tarih,
    required this.acik,
    this.dersId,
    this.baslik,
    this.aciklama,
    this.olusturmaZamani,
    this.kapanisZamani,
  });

  final int oturumId;
  final int? dersId;

  /// yyyy-MM-dd (oturumun yoklama tarihi).
  final String tarih;
  final bool acik;
  final String? baslik, aciklama, olusturmaZamani, kapanisZamani;

  factory OturumBilgi.fromJson(Map<String, dynamic> j) => OturumBilgi(
        oturumId: (j['oturumId'] as num).toInt(),
        dersId: (j['dersId'] as num?)?.toInt(),
        tarih: (j['tarih'] ?? '').toString(),
        acik: j['durum'] == 'OPEN' || j['aktifMi'] == true,
        baslik: j['baslik'] as String?,
        aciklama: j['aciklama'] as String?,
        olusturmaZamani: j['olusturmaZamani'] as String?,
        kapanisZamani: j['kapanisZamani'] as String?,
      );
}

/// Saat dilimi ofsetli ISO-8601 zaman: 2026-12-06T09:15:20+03:00 (sunucu çekim anını doğru okusun).
String isoZamanOfsetli(DateTime d) {
  final l = d.toLocal();
  String iki(int n) => n.toString().padLeft(2, '0');
  final o = l.timeZoneOffset;
  final isaret = o.isNegative ? '-' : '+';
  final dk = o.inMinutes.abs();
  return '${isoTarih(l)}T${iki(l.hour)}:${iki(l.minute)}:${iki(l.second)}$isaret${iki(dk ~/ 60)}:${iki(dk % 60)}';
}

String isoTarih(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
