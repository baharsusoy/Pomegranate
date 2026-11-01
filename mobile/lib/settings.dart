import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum TemaSecimi { hibrit, koyu, sistem }

/// Telefonda saklanan ayarlar (backend'e gitmez).
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs);

  static const _kUrl = 'backendUrl';
  static const _kEsik = 'esik';
  static const _kTema = 'tema';
  static const _kCanlilik = 'canlilik';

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

  /// Kiosk'ta "gözlerini kapatıp aç" canlılık kontrolü. Varsayılan kapalı (yoklamayı yavaşlatır).
  bool get canlilik => _prefs.getBool(_kCanlilik) ?? false;
  set canlilik(bool v) {
    _prefs.setBool(_kCanlilik, v);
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
