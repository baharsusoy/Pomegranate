import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_client.dart';
import 'models/models.dart';

/// Bağlantı yokken alınan bir yoklama.
class BekleyenYoklama {
  BekleyenYoklama({
    required this.dersId,
    required this.dersKodu,
    required this.ogrenciNo,
    required this.adSoyad,
    required this.zaman,
  });

  final int dersId;
  final String dersKodu, ogrenciNo, adSoyad;
  final DateTime zaman;

  bool get bugun => _ayniGun(zaman, DateTime.now());

  Map<String, dynamic> toJson() => {
        'dersId': dersId,
        'dersKodu': dersKodu,
        'ogrenciNo': ogrenciNo,
        'adSoyad': adSoyad,
        'zaman': zaman.toIso8601String(),
      };

  factory BekleyenYoklama.fromJson(Map<String, dynamic> j) => BekleyenYoklama(
        dersId: (j['dersId'] as num).toInt(),
        dersKodu: (j['dersKodu'] ?? '') as String,
        ogrenciNo: (j['ogrenciNo'] ?? '') as String,
        adSoyad: (j['adSoyad'] ?? '') as String,
        zaman: DateTime.parse(j['zaman'] as String),
      );
}

bool _ayniGun(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Çevrimdışı yoklama kuyruğu + öğrenci (yüz vektörü) önbelleği. Tamamen telefonda.
///
/// Önemli: backend yoklamanın tarihini, isteğin geldiği güne göre yazar. Bu yüzden
/// kuyruktaki kayıtlar yalnızca alındıkları gün gönderilir; günü geçmiş kayıtlar
/// gönderilmez, Ayarlar'da "gönderilemedi" olarak gösterilir.
class YoklamaKuyrugu extends ChangeNotifier {
  YoklamaKuyrugu._();
  static final YoklamaKuyrugu instance = YoklamaKuyrugu._();

  static const _kKuyruk = 'kuyruk_v1';
  static const _kOgrenciler = 'ogrenci_onbellek_v1';
  static const _kOnbellekZaman = 'ogrenci_onbellek_zaman';

  SharedPreferences? _prefs;
  final List<BekleyenYoklama> _liste = [];
  bool _gonderiyor = false;
  Timer? _zamanlayici;

  List<BekleyenYoklama> get hepsi => List.unmodifiable(_liste);
  List<BekleyenYoklama> get bugunku => _liste.where((b) => b.bugun).toList();
  List<BekleyenYoklama> get gunuGecmis => _liste.where((b) => !b.bugun).toList();
  int bekleyenSayisi(int dersId) => _liste.where((b) => b.bugun && b.dersId == dersId).length;

  Future<void> yukle() async {
    _prefs = await SharedPreferences.getInstance();
    _liste
      ..clear()
      ..addAll((_prefs!.getStringList(_kKuyruk) ?? []).map((s) {
        try {
          return BekleyenYoklama.fromJson(jsonDecode(s) as Map<String, dynamic>);
        } catch (_) {
          return null;
        }
      }).whereType<BekleyenYoklama>());
    notifyListeners();
  }

  Future<void> _kaydet() async {
    await _prefs?.setStringList(_kKuyruk, _liste.map((b) => jsonEncode(b.toJson())).toList());
    notifyListeners();
  }

  /// Bugün bu derste bu öğrenci zaten kuyrukta mı?
  bool kuyrukta(int dersId, String ogrenciNo) =>
      _liste.any((b) => b.bugun && b.dersId == dersId && b.ogrenciNo == ogrenciNo);

  /// Kuyruğa ekler. Aynı gün aynı ders/öğrenci zaten varsa false döner.
  Future<bool> ekle(Ders ders, Ogrenci o) async {
    if (kuyrukta(ders.dersId, o.ogrenciNo)) return false;
    _liste.add(BekleyenYoklama(
      dersId: ders.dersId,
      dersKodu: ders.dersKodu,
      ogrenciNo: o.ogrenciNo,
      adSoyad: o.adSoyad,
      zaman: DateTime.now(),
    ));
    await _kaydet();
    return true;
  }

  /// Bugünkü kayıtları göndermeyi dener. (gönderilen, hâlâ bekleyen) döner.
  Future<(int, int)> gonder(ApiClient api) async {
    if (_gonderiyor) return (0, bugunku.length);
    _gonderiyor = true;
    var gonderilen = 0;
    try {
      for (final b in bugunku) {
        try {
          await api.yoklamaAl(b.dersId, b.ogrenciNo); // success ya da ignored: ikisi de tamam
          _liste.remove(b);
          gonderilen++;
        } on ApiException catch (e) {
          if (e.baglanti) break; // hâlâ bağlantı yok: sonra tekrar dene
          _liste.remove(b); // sunucu reddetti (ör. öğrenci silinmiş): tekrar denemenin anlamı yok
        }
      }
    } finally {
      _gonderiyor = false;
      await _kaydet();
    }
    return (gonderilen, bugunku.length);
  }

  Future<void> gunuGecmisleriSil() async {
    _liste.removeWhere((b) => !b.bugun);
    await _kaydet();
  }

  /// Uygulama açıkken arka planda periyodik gönderim.
  void otomatikBaslat(ApiClient Function() api) {
    _zamanlayici?.cancel();
    _zamanlayici = Timer.periodic(const Duration(seconds: 20), (_) {
      if (bugunku.isNotEmpty) unawaited(gonder(api()));
    });
  }

  void durdur() {
    _zamanlayici?.cancel();
    _zamanlayici = null;
  }

  // ---------- Öğrenci önbelleği (çevrimdışı tanıma için) ----------

  Future<void> ogrencileriSakla(List<Ogrenci> l) async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(_kOgrenciler, jsonEncode(l.map((o) => o.toJson()).toList()));
    await _prefs!.setString(_kOnbellekZaman, DateTime.now().toIso8601String());
  }

  Future<List<Ogrenci>?> onbellektekiOgrenciler() async {
    _prefs ??= await SharedPreferences.getInstance();
    final s = _prefs!.getString(_kOgrenciler);
    if (s == null) return null;
    try {
      return (jsonDecode(s) as List).map((e) => Ogrenci.fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return null;
    }
  }

  DateTime? get onbellekZamani {
    final s = _prefs?.getString(_kOnbellekZaman);
    return s == null ? null : DateTime.tryParse(s);
  }

  /// Sunucudan öğrencileri çeker ve önbelleğe yazar; ulaşılamazsa önbelleği döner.
  /// (liste, önbellekten mi geldi) döner. İkisi de yoksa hatayı fırlatır.
  Future<(List<Ogrenci>, bool)> ogrencilerOnbellekli(ApiClient api) async {
    try {
      final l = await api.ogrenciler();
      unawaited(ogrencileriSakla(l));
      return (l, false);
    } on ApiException catch (e) {
      if (!e.baglanti) rethrow;
      final c = await onbellektekiOgrenciler();
      if (c == null) rethrow;
      return (c, true);
    }
  }
}
