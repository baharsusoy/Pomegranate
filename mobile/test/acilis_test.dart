import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pomegranate_mobile/kuyruk.dart';
import 'package:pomegranate_mobile/main.dart';
import 'package:pomegranate_mobile/settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('uygulama açılıyor', (t) async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    await t.runAsync(() => YoklamaKuyrugu.instance.yukle(factory: databaseFactoryFfi, yol: inMemoryDatabasePath));
    final s = await AppSettings.load();
    await t.pumpWidget(AppScope(settings: s, child: const PomegranateApp()));
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Dersler'), findsWidgets);
    // Veritabanı sorguları gerçek zamanda çalışır; bitmelerini bekle.
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await t.pump();
    // Telefonda veri yok: ilk açılışta senkronize etme çağrısı görünür (sunucu beklenmez).
    expect(find.text('Senkronize et'), findsWidgets);
    // Arka plandaki sync isteğinin zaman aşımı sayacı bitsin.
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });
}
