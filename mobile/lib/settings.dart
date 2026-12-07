import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum TemaSecimi { hibrit, koyu, sistem }

/// Gezici yoklamada kamera akışının çözünürlüğü. 1080p uzaktaki yüze daha çok piksel düşürür
/// ama her kare ~2,25 kat büyük: telefon daha çok ısınır.
enum GeziciCozunurluk {
  p720('720p'),
  p1080('1080p');

  const GeziciCozunurluk(this.ad);
  final String ad;
}

/// Telefonda saklanan ayarlar (backend'e gitmez).
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs);

  static const _kUrl = 'backendUrl';
  static const _kEsik = 'esik';
  static const _kTema = 'tema';
  static const _kOnaySesi = 'onaySesi';
  static const _kGeziciCozunurluk = 'geziciCozunurluk';

  final SharedPreferences _prefs;

  static Future<AppSettings> load() async => AppSettings._(await SharedPreferences.getInstance());

  /// Örn. http://192.168.1.24:8080 — sonuna /api eklenir.
  String get backendUrl => _prefs.getString(_kUrl) ?? 'http://192.168.1.24:8080';
  set backendUrl(String v) {
    var s = v.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    _prefs.setString(_kUrl, s);
    notifyListeners();
  }

  /// Kosinüs benzerliği eşiği.
  double get esik => _prefs.getDouble(_kEsik) ?? 0.70;
  set esik(double v) {
    _prefs.setDouble(_kEsik, v);
    notifyListeners();
  }

  /// Yoklamada öğrenci tanınınca (kutu yeşile dönünce) onay sesi çalsın mı. Varsayılan açık.
  bool get onaySesi => _prefs.getBool(_kOnaySesi) ?? true;
  set onaySesi(bool v) {
    _prefs.setBool(_kOnaySesi, v);
    notifyListeners();
  }

  /// Gezici yoklama kamera çözünürlüğü. Varsayılan 720p.
  GeziciCozunurluk get geziciCozunurluk => GeziciCozunurluk.values.firstWhere(
        (c) => c.name == _prefs.getString(_kGeziciCozunurluk),
        orElse: () => GeziciCozunurluk.p720,
      );
  set geziciCozunurluk(GeziciCozunurluk c) {
    _prefs.setString(_kGeziciCozunurluk, c.name);
    notifyListeners();
  }

  /// Varsayılan: Hibrit.
  TemaSecimi get tema => TemaSecimi.values.firstWhere(
        (t) => t.name == _prefs.getString(_kTema),
        orElse: () => TemaSecimi.hibrit,
      );
  set tema(TemaSecimi t) {
    _prefs.setString(_kTema, t.name);
    notifyListeners();
  }

  ThemeMode get themeMode => switch (tema) {
        TemaSecimi.hibrit => ThemeMode.light,
        TemaSecimi.koyu => ThemeMode.dark,
        TemaSecimi.sistem => ThemeMode.system,
      };
}

/// Ayarları ağaç boyunca taşır: `AppScope.of(context)`.
class AppScope extends InheritedNotifier<AppSettings> {
  const AppScope({super.key, required AppSettings settings, required super.child}) : super(notifier: settings);

  static AppSettings of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppSettings read(BuildContext context) =>
      (context.getElementForInheritedWidgetOfExactType<AppScope>()!.widget as AppScope).notifier!;
}
