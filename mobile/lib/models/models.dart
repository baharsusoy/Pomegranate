import 'dart:convert';

class Ders {
  Ders({required this.dersId, required this.dersKodu, required this.dersAdi});

  final int dersId;
  final String dersKodu;
  final String dersAdi;

  factory Ders.fromJson(Map<String, dynamic> j) => Ders(
        dersId: (j['dersId'] as num).toInt(),
        dersKodu: (j['dersKodu'] ?? '') as String,
        dersAdi: (j['dersAdi'] ?? '') as String,
      );

  /// Kart üzerindeki iki harflik kısaltma: "Yazılım Mühendisliği" → "YM".
  String get kisa => basHarfler(dersAdi);
}

class Ogrenci {
  Ogrenci({required this.ogrenciId, required this.ogrenciNo, required this.adSoyad, this.yuzVeri});

  final int ogrenciId;
  final String ogrenciNo;
  final String adSoyad;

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

  /// Çözülmüş vektör önbelleği: aynı öğrenci için 12 KB JSON'u tekrar tekrar çözmez.
  late final YuzVektoru? vektor = YuzVektoru.tryParse(yuzVeri);
}

/// `formatYoklamaListesi` çıktısı.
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
    this.yerelId,
    this.bekliyor = false,
  });

  /// Sunucudaki kayıt için yoklamaId > 0. Telefonda alınmış kayıtta 0, [yerelId] dolu.
  final int yoklamaId, ogrenciId, dersId;
  final String ogrenciNo, adSoyad, dersKodu, dersAdi;
  final DateTime tarih;
  final String? yerelId;

  /// Telefonda alındı, sunucuya henüz gitmedi.
  final bool bekliyor;

  bool get yerel => yerelId != null;

  factory YoklamaKaydi.fromJson(Map<String, dynamic> j) => YoklamaKaydi(
        yoklamaId: (j['yoklamaId'] as num).toInt(),
        ogrenciId: (j['ogrenciId'] as num).toInt(),
        ogrenciNo: (j['ogrenciNo'] ?? '') as String,
        adSoyad: (j['adSoyad'] ?? '') as String,
        dersId: (j['dersId'] as num).toInt(),
        dersKodu: (j['dersKodu'] ?? '') as String,
        dersAdi: (j['dersAdi'] ?? '') as String,
        tarih: DateTime.parse(j['tarih'] as String),
      );

  String get bas => basHarfler(adSoyad);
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
/// Yoklama oturumu (sunucu, oturum destekli backend). Bir derste aynı anda en fazla bir açık oturum olur.
class OturumBilgi {
  const OturumBilgi({required this.oturumId, required this.tarih, required this.acik});

  final int oturumId;

  /// yyyy-MM-dd (oturumun yoklama tarihi).
  final String tarih;
  final bool acik;

  factory OturumBilgi.fromJson(Map<String, dynamic> j) => OturumBilgi(
        oturumId: (j['oturumId'] as num).toInt(),
        tarih: (j['tarih'] ?? '').toString(),
        acik: j['durum'] == 'OPEN' || j['aktifMi'] == true,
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
