import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'auth/hesap.dart';
import 'screens/ayarlar_screen.dart';
import 'screens/dersler_screen.dart';
import 'screens/giris_screen.dart';
import 'screens/ogrenciler_screen.dart';
import 'kuyruk.dart';
import 'settings.dart';
import 'theme/app_theme.dart';
import 'widgets/nar_widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Bir ekran çizilirken hata olursa gri/siyah kutu yerine mesaj göster.
  ErrorWidget.builder = (d) => Material(
        color: NarColors.bordo,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Ekran hatası:\n${d.exceptionAsString()}',
                textAlign: TextAlign.center, style: const TextStyle(color: NarColors.acikPembe)),
          ),
        ),
      );
  // Hiçbir koşulda siyah ekranda kalmasın: önce bir şey çiz, ayarları sonra yükle.
  runApp(const _Acilis());
}

/// Ayarları yükler; hata olursa ekranda gösterir.
class _Acilis extends StatefulWidget {
  const _Acilis();

  @override
  State<_Acilis> createState() => _AcilisState();
}

class _AcilisState extends State<_Acilis> {
  AppSettings? _ayarlar;
  Object? _hata;
  bool _hazir = false;

  @override
  void initState() {
    super.initState();
    _yukle();
  }

  Future<void> _yukle() async {
    // Logo en az ~1,2 sn görünsün (sunum için), ayarlar bu sırada yüklenir.
    final bekle = Future<void>.delayed(const Duration(milliseconds: 1200));
    try {
      final s = await AppSettings.load().timeout(const Duration(seconds: 5));
      // Son giriş yapan hoca varsa onun veritabanı açılır (internetsiz de çalışır).
      await Hesap.instance.yukle().timeout(const Duration(seconds: 5));
      final hoca = Hesap.instance.hoca;
      if (hoca != null) await YoklamaKuyrugu.instance.yukle(hoca: hoca).timeout(const Duration(seconds: 20));
      await bekle;
      if (mounted) {
        setState(() {
          _ayarlar = s;
          _hazir = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _hata = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _ayarlar;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      child: _hazir && s != null
          ? AppScope(key: const ValueKey('app'), settings: s, child: const PomegranateApp())
          : MaterialApp(
              key: const ValueKey('acilis'),
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                backgroundColor: const Color(0xFF2B0711),
                body: Stack(fit: StackFit.expand, children: [
                  Image.asset('assets/images/acilis.jpg', fit: BoxFit.cover),
                  if (_hata != null)
                    Positioned(
                      left: 24,
                      right: 24,
                      bottom: 48,
                      child: Text(
                        'Açılış hatası:\n$_hata',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: NarColors.acikPembe, fontSize: 14),
                      ),
                    ),
                ]),
              ),
            ),
    );
  }
}

class PomegranateApp extends StatelessWidget {
  const PomegranateApp({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return MaterialApp(
      title: 'Pomegranate',
      debugShowCheckedModeBanner: false,
      theme: hibritTheme, // varsayılan
      darkTheme: narKoyuTheme,
      themeMode: s.themeMode,
      locale: const Locale('tr', 'TR'),
      supportedLocales: const [Locale('tr', 'TR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const Kok(),
    );
  }
}

/// Hesap varsa ana ekran, yoksa giriş ekranı. Çıkış yapılınca giriş ekranına döner.
class Kok extends StatelessWidget {
  const Kok({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Hesap.instance,
      builder: (context, _) => Hesap.instance.girisli && YoklamaKuyrugu.instance.acik
          ? AnaKabuk(key: ValueKey(Hesap.instance.hoca!.hocaId))
          : const GirisScreen(),
    );
  }
}

/// Dersler / Öğrenciler / Ayarlar + bordo alt menü.
class AnaKabuk extends StatefulWidget {
  const AnaKabuk({super.key});

  @override
  State<AnaKabuk> createState() => _AnaKabukState();
}

class _AnaKabukState extends State<AnaKabuk> {
  int _sekme = 0;

  @override
  void initState() {
    super.initState();
    // Ekranlar telefondaki veritabanından hemen açılır. Sunucuya ulaşılırsa arka planda bir kez
    // sessizce senkronize edilir; ulaşılamazsa bir şey olmaz.
    // Token yoksa (süresi dolmuş) sessizce atlanır; Ayarlar'da "tekrar giriş yap" görünür.
    unawaited(YoklamaKuyrugu.instance.senkronize(apiOf(context)));
    // Telefonda bekleyen değişiklikler, uygulama açıkken 20 sn'de bir gönderilmeye çalışılır.
    YoklamaKuyrugu.instance.otomatikBaslat(() => apiOf(context));
  }

  @override
  void dispose() {
    YoklamaKuyrugu.instance.durdur();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _sekme,
        children: const [DerslerScreen(), OgrencilerScreen(), AyarlarScreen()],
      ),
      bottomNavigationBar: NarNav(secili: _sekme, onSec: (i) => setState(() => _sekme = i)),
    );
  }
}
