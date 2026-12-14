import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/api/api_client.dart';
import 'package:pomegranate_mobile/kuyruk.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sahte_sunucu.dart';

void main() {
  late SahteSunucu s;
  late SahteApi api;
  final k = YoklamaKuyrugu.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    s = SahteSunucu();
    api = SahteApi(s);
    await k.yukle(hoca: s.hocalar[1]!, factory: databaseFactoryFfi, yol: inMemoryDatabasePath);
  });

  tearDown(() => k.kapat());

  test('telefonda oluşturulup gönderilmemiş ders internetsiz silinir, bekleyen işlemleri de gider', () async {
    api.baglantiYok = true;
    final d = await k.dersEkle('YEREL', 'Yerel ders');
    final o = await k.ogrenciKaydet('1', 'Bir', null);
    await k.oturumaYaz(d, o, 1);
    expect(k.bekleyenSayisi, 4);
    await k.dersSil(api, d);
    expect(await k.dersler(), isEmpty);
    expect(k.bekleyenSayisi, 1, reason: 'yalnızca öğrenci kaydı kalır');
    expect(s.cagrilar, isEmpty);
  });

  test('sunucudaki ders silmek internet ister; silinince oturum ve yoklamaları da gider', () async {
    final dersId = s.dersVer('BSM301', 'İşletim');
    s.ogrenciVer('1', 'Bir');
    await k.senkronize(api);
    final d = (await k.dersler()).single;
    await k.oturumaYaz(d, (await k.ogrenci('1'))!, 1);
    await k.senkronize(api);
    expect(s.yoklamalar.length, 1);

    api.baglantiYok = true;
    await expectLater(k.dersSil(api, d), throwsA(isA<ApiException>().having((e) => e.baglanti, 'baglanti', isTrue)));
    expect((await k.dersler()).length, 1, reason: 'sunucudan silinmeden telefondan silinmez');

    api.baglantiYok = false;
    expect(await k.dersSil(api, d), 1);
    expect(s.dersler.containsKey(dersId), isFalse);
    expect(s.oturumlar, isEmpty);
    expect(await k.dersler(), isEmpty);
    expect(await k.kayitlar(), isEmpty);
  });

  test('öğrenci silme: hoca için 403, yönetici siler; gönderilmemiş öğrenci internetsiz silinir', () async {
    s.ogrenciVer('1', 'Bir');
    await k.senkronize(api);
    final o = (await k.ogrenci('1'))!;
    await expectLater(k.ogrenciSil(api, o), throwsA(isA<ApiException>().having((e) => e.yasak, 'yasak', isTrue)));
    expect(await k.ogrenci('1'), isNotNull);

    await k.ogrenciSil(SahteApi(s, admin: true), o);
    expect(s.ogrenciler, isEmpty);
    expect(await k.ogrenci('1'), isNull);

    api.baglantiYok = true;
    final yerel = await k.ogrenciKaydet('2', 'İki', null);
    await k.ogrenciGuncelle('2', adSoyad: 'İki yeni');
    expect(k.bekleyenSayisi, 1, reason: 'güncelleme gönderilmemiş kayda eklendi');
    await k.ogrenciSil(api, yerel);
    expect(k.bekleyenSayisi, 0);
  });

  test('ders başka hocaya geçince telefondan da kalkar; o dersin bekleyen yoklaması reddedilir, görünür kalır', () async {
    final dersId = s.dersVer('BSM303', 'Devre');
    s.ogrenciVer('1', 'Bir');
    await k.senkronize(api);
    await k.oturumaYaz((await k.dersler()).single, (await k.ogrenci('1'))!, 1);
    s.dersler[dersId]!.hoca = 2; // yönetici dersi başka hocaya verdi
    final r = await k.senkronize(api);
    expect(r.hata, isNull, reason: r.ozet);
    expect(await k.dersler(), isEmpty);
    expect(k.bekleyenSayisi, 0);
    expect(k.reddedilen.map((x) => x.tur), ['oturum_ac', 'yoklama']);
    expect(k.reddedilen.last.aciklama, contains('BSM303'));
  });
}
