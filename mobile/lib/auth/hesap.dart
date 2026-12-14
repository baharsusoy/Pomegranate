import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';
import '../models/models.dart';

/// Token ve son giriş yapan hocanın saklandığı yer. Testlerde [BellekDeposu] kullanılır.
abstract class HesapDeposu {
  Future<String?> oku(String anahtar);
  Future<void> yaz(String anahtar, String deger);
  Future<void> sil(String anahtar);
}

/// Android Keystore ile şifrelenmiş depo.
class GuvenliDepo implements HesapDeposu {
  static const _d = FlutterSecureStorage();
  @override
  Future<String?> oku(String anahtar) => _d.read(key: anahtar);
  @override
  Future<void> yaz(String anahtar, String deger) => _d.write(key: anahtar, value: deger);
  @override
  Future<void> sil(String anahtar) => _d.delete(key: anahtar);
}

class BellekDeposu implements HesapDeposu {
  final Map<String, String> m = {};
  @override
  Future<String?> oku(String anahtar) async => m[anahtar];
  @override
  Future<void> yaz(String anahtar, String deger) async => m[anahtar] = deger;
  @override
  Future<void> sil(String anahtar) async => m.remove(anahtar);
}

/// Giriş yapan öğretmen ve JWT.
///
/// * Uygulama internetsiz de açılır: son giriş yapan hoca telefonda saklanır, ekranlar telefondaki
///   veritabanından çalışır.
/// * Senkron için geçerli bir token gerekir. Token 12 saatte dolar (yenileme yok); dolunca ya da
///   sunucu 401 döndürünce token silinir, hoca kalır. Bekleyen kayıtlar silinmez; hoca tekrar
///   giriş yapınca gönderilir.
class Hesap extends ChangeNotifier {
  Hesap({HesapDeposu? depo}) : _depo = depo ?? GuvenliDepo();

  static Hesap instance = Hesap();

  final HesapDeposu _depo;

  static const _kToken = 'token';
  static const _kBitis = 'token_bitis';
  static const _kHoca = 'hoca';

  String? _token;
  DateTime? _bitis;
  Hoca? _hoca;

  Hoca? get hoca => _hoca;

  /// Telefonda bir hoca hesabı var (token geçerli olmasa da uygulama açılır).
  bool get girisli => _hoca != null;

  /// Senkron yapılabilir mi? (Bitişe 1 dakikadan az kaldıysa geçersiz sayılır.)
  bool get tokenGecerli =>
      _token != null && (_bitis == null || DateTime.now().isBefore(_bitis!.subtract(const Duration(minutes: 1))));

  /// Geçerli token (yoksa null).
  String? get token => tokenGecerli ? _token : null;

  DateTime? get tokenBitis => _bitis;

  Future<void> yukle() async {
    try {
      _token = await _depo.oku(_kToken);
      _bitis = DateTime.tryParse(await _depo.oku(_kBitis) ?? '');
      final h = await _depo.oku(_kHoca);
      _hoca = h == null ? null : Hoca.fromJson((jsonDecode(h) as Map).cast<String, dynamic>());
    } catch (_) {
      // Bozuk depo: girişsiz başla.
      _token = null;
      _bitis = null;
      _hoca = null;
    }
    notifyListeners();
  }

  /// Giriş ya da kayıt başarılı.
  Future<void> girisYapildi(GirisSonucu g) async {
    _token = g.token;
    _bitis = DateTime.now().add(Duration(minutes: g.gecerlilikDakika));
    _hoca = g.hoca;
    await _depo.yaz(_kToken, g.token);
    await _depo.yaz(_kBitis, _bitis!.toIso8601String());
    await _depo.yaz(_kHoca, jsonEncode(g.hoca.toJson()));
    notifyListeners();
  }

  /// Profil bilgisi güncellendi (ad, e-posta, rol…).
  Future<void> hocaGuncellendi(Hoca h) async {
    if (_hoca != null && h.hocaId != _hoca!.hocaId) return;
    _hoca = h;
    await _depo.yaz(_kHoca, jsonEncode(h.toJson()));
    notifyListeners();
  }

  /// Sunucu 401 döndürdü: token geçersiz. Hoca kalır (uygulama çalışmaya devam eder).
  void tokenGecersiz() {
    if (_token == null) return;
    _token = null;
    _bitis = null;
    _depo.sil(_kToken);
    _depo.sil(_kBitis);
    notifyListeners();
  }

  /// Çıkış: token ve hoca silinir. Telefondaki veritabanı silinmez; aynı hoca tekrar girince kaldığı yerden devam eder.
  Future<void> cikis() async {
    _token = null;
    _bitis = null;
    _hoca = null;
    await _depo.sil(_kToken);
    await _depo.sil(_kBitis);
    await _depo.sil(_kHoca);
    notifyListeners();
  }
}
