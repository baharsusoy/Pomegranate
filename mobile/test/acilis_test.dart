import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/auth/hesap.dart';
import 'package:pomegranate_mobile/kuyruk.dart';
import 'package:pomegranate_mobile/main.dart';
import 'package:pomegranate_mobile/models/models.dart';
import 'package:pomegranate_mobile/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets('telefonda hesap yoksa giriş ekranı açılır', (t) async {
    SharedPreferences.setMockInitialValues({});
    Hesap.instance = Hesap(depo: BellekDeposu());
    await t.runAsync(() => Hesap.instance.yukle());
    final s = await AppSettings.load();
    await t.pumpWidget(AppScope(settings: s, child: const PomegranateApp()));
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Giriş yap'), findsWidgets);
    expect(find.text('Kayıt ol'), findsWidgets);
  });

  testWidgets('hesap varsa (token süresi dolmuş olsa da) uygulama internetsiz açılır', (t) async {
    SharedPreferences.setMockInitialValues({});
    final depo = BellekDeposu()
      ..m['hoca'] = '{"hocaId":1,"adSoyad":"Ayşe Yılmaz","kullaniciAdi":"ayse","rol":"HOCA","aktif":true}';
    Hesap.instance = Hesap(depo: depo);
    await t.runAsync(() async {
      await Hesap.instance.yukle();
      await YoklamaKuyrugu.instance.yukle(
        hoca: Hoca(hocaId: 1, adSoyad: 'Ayşe Yılmaz', kullaniciAdi: 'ayse'),
        factory: databaseFactoryFfi,
        yol: inMemoryDatabasePath,
      );
    });
    expect(Hesap.instance.girisli, isTrue);
    expect(Hesap.instance.tokenGecerli, isFalse);
    final s = await AppSettings.load();
    await t.pumpWidget(AppScope(settings: s, child: const PomegranateApp()));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('Dersler'), findsWidgets);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    // Telefonda veri yok: ilk senkron çağrısı görünür.
    expect(find.text('Senkronize et'), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.runAsync(() => YoklamaKuyrugu.instance.kapat());
  });
}
