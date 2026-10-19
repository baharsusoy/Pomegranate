import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pomegranate_mobile/main.dart';
import 'package:pomegranate_mobile/settings.dart';

void main() {
  testWidgets('uygulama açılıyor', (t) async {
    SharedPreferences.setMockInitialValues({});
    final s = await AppSettings.load();
    await t.pumpWidget(AppScope(settings: s, child: const PomegranateApp()));
    await t.pump(const Duration(seconds: 2));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Dersler'), findsWidgets);
  });
}
