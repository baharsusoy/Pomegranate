import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/api/api_client.dart';
import 'package:pomegranate_mobile/kuyruk.dart';
import 'package:pomegranate_mobile/models/models.dart';
import 'package:pomegranate_mobile/sync/sync_uzak.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sahte_sunucu.dart';

const _yuz = '{"v":1,"embeddings":[[0.5]]}';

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

  Future<Ders> dersi(String kod) async => (await k.dersler()).firstWhere((d) => d.dersKodu == kod);
  Future<Ogrenci> ogr(String no) async => (await k.ogrenci(no))!;

  test('boştaki dersi sahiplenince senkronda telefona gelir; alınmış ders 409 verir', () async {
    final bos = s.dersVer('BSM308', 'Web Programlama', hoca: null);
    final baskasinin = s.dersVer('BSM311', 'Ağlar', hoca: 2);
    await k.senkronize(api);
    expect((await k.dersler()).map((d) => d.dersKodu), isNot(contains('BSM308')));
    expect((await api.bostaDersler()).map((d) => d.dersId), [bos]);

    await api.dersSahiplen(bos);
    await k.senkronize(api);
    expect((await k.dersler()).map((d) => d.dersKodu), contains('BSM308'));
    expect(await api.bostaDersler(), isEmpty);

    await expectLater(api.dersSahiplen(baskasinin), throwsA(isA<ApiException>().having((e) => e.cakisma, 'cakisma', isTrue)));
    expect((await k.dersler()).map((d) => d.dersKodu), isNot(contains('BSM311')));
  });

  test('internetsiz ders + öğrenci + derse kayıt + yoklama → senkronda sunucu aynı olur', () async {
    api.baglantiYok = true;
    final d = await k.dersEkle('BSM999', 'Deneme Dersi');
    final o = await k.ogrenciKaydet('2201', 'Ali Veli', _yuz);
    expect(await k.derseEkle(d.dersId, '2201'), isTrue);
    expect(await k.oturumaYaz(d, o, 1), isTrue);
    expect(await k.oturumaYaz(d, o, 1), isFalse, reason: 'aynı oturumda ikinci kez yazılmaz');

    expect(d.dersId, lessThan(0));
    expect(o.ogrenciId, lessThan(0));
    expect(k.bekleyenSayisi, 5); // ders, öğrenci, derse kayıt, oturum aç, yoklama
    final yerel = await k.kayitlar(dersId: d.dersId);
    expect(yerel.single.bekliyor, isTrue);
    expect(yerel.single.oturumlar, ['Başta']);

    var r = await k.senkronize(api);
    expect(r.hata, isNotNull);
    expect(k.bekleyenSayisi, 5, reason: 'bağlantı yokken hiçbir şey kaybolmaz');

    api.baglantiYok = false;
    r = await k.senkronize(api);
    expect(r.hata, isNull, reason: r.ozet);
    expect(k.bekleyenSayisi, 0);

    // Sunucu
    final sd = s.dersler.values.single;
    expect((sd.kod, sd.hoca), ('BSM999', 1));
    final so = s.ogrenciler.values.single;
    expect(so.ogrenciNo, '2201');
    expect(s.kayitlar.keys.single, (sd.id, so.ogrenciId));
    final ot = s.oturumlar.values.single;
    expect((ot.baslik, ot.acik), ('Başta', true));
    expect(s.yoklamalar.values.single.oturum, ot.id);

    // Telefon: geçici id'ler sunucununkilerle değişti, veri aynı.
    final d2 = await dersi('BSM999');
    expect(d2.dersId, sd.id);
    expect((await ogr('2201')).ogrenciId, so.ogrenciId);
    final kayit = (await k.kayitlar(dersId: sd.id)).single;
    expect(kayit.bekliyor, isFalse);
    expect(kayit.yoklamaId, s.yoklamalar.keys.single);
    expect((await k.dersOgrencileri(sd.id)).single.ogrenciNo, '2201');
    final yerelOturum = await k.db.ham.query('yoklama_oturumlari');
    expect(yerelOturum.single['oturum_id'], ot.id);
    expect(yerelOturum.single['durum'], 'OPEN');
  });

  test('başka oturuma geçince öncekisi kapanır, geri dönünce yeniden açılır (sunucuda da)', () async {
    final dersId = s.dersVer('BSM301', 'İşletim Sistemleri');
    for (final no in ['1', '2', '3']) {
      s.ogrenciVer(no, 'Öğrenci $no');
    }
    await k.senkronize(api);
    final d = await dersi('BSM301');
    expect(d.dersId, dersId);

    await k.oturumaYaz(d, await ogr('1'), 1);
    await k.oturumaYaz(d, await ogr('2'), 2);
    expect(await k.oturumSayilari(dersId, DateTime.now()), {1: 1, 2: 1});
    var acik = await k.db.ham.query('yoklama_oturumlari', where: "durum = 'OPEN'");
    expect(acik.single['baslik'], 'Ortada');

    var r = await k.senkronize(api);
    expect(r.hata, isNull, reason: r.ozet);
    expect(k.bekleyenSayisi, 0);
    expect({for (final o in s.oturumlar.values) o.baslik: o.acik}, {'Başta': false, 'Ortada': true});

    // 1. oturuma geri dön: 2 kapanır, 1 yeniden açılır.
    await k.oturumaYaz(d, await ogr('3'), 1);
    r = await k.senkronize(api);
    expect(r.hata, isNull, reason: r.ozet);
    expect(k.bekleyenSayisi, 0);
    expect({for (final o in s.oturumlar.values) o.baslik: o.acik}, {'Başta': true, 'Ortada': false});
    expect(s.yoklamalar.length, 3);
    expect(await k.oturumdakiler(dersId, DateTime.now(), 1), {'1', '3'});

    // Oturumu bitir → sunucuda da kapanır.
    await k.oturumuBitir(dersId, DateTime.now(), 1);
    await k.senkronize(api);
    expect(s.oturumlar.values.every((o) => !o.acik), isTrue);
    expect(await k.bitenOturum(dersId, DateTime.now()), 1);
  });

  test('cevap kaybolsa da tekrar denemede çift kayıt oluşmaz', () async {
    api.baglantiYok = true;
    final d = await k.dersEkle('BSM777', 'Kayıp Cevap');
    final o = await k.ogrenciKaydet('5', 'Beş', _yuz);
    await k.oturumaYaz(d, o, 1);
    api.baglantiYok = false;

    for (final istek in ['dersEkle', 'ogrenciKaydet', 'oturumAc', 'bulkScan']) {
      api.cevapKaybolsun.add(istek);
      final r = await k.senkronize(api);
      expect(r.hata, isNotNull, reason: '$istek cevabı kayboldu');
    }
    final r = await k.senkronize(api);
    expect(r.hata, isNull, reason: r.ozet);
    expect(k.bekleyenSayisi, 0);
    expect(s.dersler.length, 1);
    expect(s.ogrenciler.length, 1);
    expect(s.oturumlar.length, 1);
    expect(s.yoklamalar.length, 1);
    expect((await k.dersler()).single.dersId, s.dersler.keys.single);
  });

  test('ders kodu sunucuda varsa: benimse bağlanır, boştaysa üzerime alınır, başkasınınsa reddedilir', () async {
    s.dersVer('A1', 'Benim', hoca: 1);
    final bosta = s.dersVer('B1', 'Boşta', hoca: null);
    s.dersVer('C1', 'Başkasının', hoca: 2);
    final a = await k.dersEkle('a1', 'Benim (telefon)');
    final b = await k.dersEkle('B1', 'Boşta (telefon)');
    final c = await k.dersEkle('C1', 'Başkasının (telefon)');
    final o = await k.ogrenciKaydet('9', 'Dokuz', _yuz);
    await k.oturumaYaz(c, o, 1);
    await k.oturumaYaz(a, o, 1);
    expect(b.dersId, lessThan(0));

    final r = await k.senkronize(api);
    expect(r.hata, isNull, reason: r.ozet);
    expect(s.dersler[bosta]!.hoca, 1, reason: 'boştaki ders üzerime alındı');
    expect(s.dersler.length, 3, reason: 'sunucuda yeni ders açılmadı');
    expect(r.uyarilar.where((u) => u.contains('A1') || u.contains('a1')), isNotEmpty);
    expect(r.uyarilar.where((u) => u.contains('B1')), isNotEmpty);

    // C1 ve ona bağlı oturum + yoklama reddedildi; A1'deki yoklama gitti.
    expect(k.reddedilen.map((x) => x.tur).toList(), ['ders_ekle', 'oturum_ac', 'yoklama']);
    expect(k.reddedilen.first.hata, contains('başka bir öğretmene ait'));
    expect(s.yoklamalar.length, 1);
    expect(s.dersler[s.yoklamalar.values.single.ders]!.kod, 'A1');

    // Telefonda: A1 ve B1 sunucu id'leriyle, C1 telefonda kaldı (silinmedi).
    final l = await k.dersler();
    expect(l.where((d) => d.dersId > 0).map((d) => d.dersKodu).toSet(), {'A1', 'B1'});
    expect(l.where((d) => d.yerel).single.dersKodu, 'C1');
    expect(k.bekleyenSayisi, 0);
  });

  test('öğrenci numarası sunucuda varsa sunucudaki esas alınır (yüz verisi değişmez)', () async {
    final id = s.ogrenciVer('2201', 'Sunucudaki Ad');
    final sunucuYuz = s.ogrenciler[id]!.yuzVeri;
    await k.ogrenciKaydet('2201', 'Telefondaki Ad', _yuz);
    final r = await k.senkronize(api);
    expect(r.hata, isNull, reason: r.ozet);
    final o = await ogr('2201');
    expect(o.ogrenciId, id);
    expect(o.adSoyad, 'Sunucudaki Ad');
    expect(o.yuzVeri, sunucuYuz);
    expect(s.ogrenciler.length, 1);
    expect(r.uyarilar.single, contains('2201'));
  });

  test('çekim, gönderilmemiş yerel değişiklikleri ezmez', () async {
    final dersId = s.dersVer('BSM317', 'Yazılım Müh.');
    final o1 = s.ogrenciVer('1', 'Bir');
    final o2 = s.ogrenciVer('2', 'İki');
    s.kayitlar[(dersId, o1)] = 9001;
    s.kayitlar[(dersId, o2)] = 9002;
    await k.senkronize(api);
    final d = await dersi('BSM317');
    expect((await k.dersOgrencileri(dersId)).length, 2);

    // Telefonda: 1'i dersten çıkar, ad değiştir, 2'ye yoklama al. Sonra yalnızca çek.
    await k.derstenCikar(dersId, '1');
    await k.ogrenciGuncelle('2', adSoyad: 'İki (yeni ad)');
    await k.oturumaYaz(d, await ogr('2'), 1);
    await Senkron(api, k.db).cek();

    expect((await k.dersOgrencileri(dersId)).map((o) => o.ogrenciNo), ['2']);
    expect((await ogr('2')).adSoyad, 'İki (yeni ad)');
    final kayit = (await k.kayitlar(dersId: dersId)).single;
    expect(kayit.bekliyor, isTrue);
    expect(await k.oturumSayilari(dersId, DateTime.now()), {1: 1});

    // Şimdi tam senkron: hepsi sunucuya gider.
    final r = await k.senkronize(api);
    expect(r.hata, isNull, reason: r.ozet);
    expect(s.kayitlar.keys, [(dersId, o2)]);
    expect(s.ogrenciler[o2]!.adSoyad, 'İki (yeni ad)');
    expect(s.yoklamalar.length, 1);
  });

  test('yoklama silme internetsiz: gönderilmemiş kayıt yalnızca telefondan, gönderilmiş kayıt sunucudan da silinir', () async {
    final dersId = s.dersVer('BSM308', 'Web');
    for (final no in ['1', '2', '3']) {
      s.ogrenciVer(no, 'Öğrenci $no');
    }
    await k.senkronize(api);
    final d = await dersi('BSM308');

    await k.oturumaYaz(d, await ogr('1'), 1);
    await k.senkronize(api); // 1: sunucuda ve telefonda pozitif id'li
    await k.oturumaYaz(d, await ogr('2'), 1);
    await k.gonder(api); // 2: gönderildi ama henüz geri çekilmedi (telefonda negatif id)
    await k.oturumaYaz(d, await ogr('3'), 1); // 3: hiç gönderilmedi
    expect(s.yoklamalar.length, 2);

    final l = await k.kayitlar(dersId: dersId);
    s.cagrilar.clear();
    api.baglantiYok = true;
    for (final x in l) {
      await k.kayitSil(x);
    }
    expect(await k.kayitlar(dersId: dersId), isEmpty);
    expect(k.bekleyenSayisi, 2, reason: '1 ve 2 için silme işlemi; 3 hiç gitmeyecek');

    api.baglantiYok = false;
    final r = await k.senkronize(api);
    expect(r.hata, isNull, reason: r.ozet);
    expect(s.yoklamalar, isEmpty);
    expect(await k.kayitlar(dersId: dersId), isEmpty);
  });

  test('derste başka cihazın açık oturumu varsa o dersin kayıtları bekler, diğerleri gider', () async {
    final dersId = s.dersVer('BSM311', 'Ağlar');
    s.ogrenciVer('1', 'Bir');
    await k.senkronize(api);
    final d = await dersi('BSM311');
    await api.oturumAc(dersId, isoTarih(DateTime.now()), baslik: 'Web paneli'); // başka cihaz

    await k.oturumaYaz(d, await ogr('1'), 1);
    await k.dersEkle('YENI1', 'Başka ders');
    var r = await k.senkronize(api);
    expect(k.bekleyenSayisi, 2, reason: 'oturum aç + yoklama bekler');
    expect(r.uyarilar.join(), contains('açık oturum'));
    expect(s.dersler.values.map((x) => x.kod), contains('YENI1'));
    // Telefonda bekleyen yoklama görünmeye devam eder.
    expect((await k.kayitlar(dersId: dersId)).single.bekliyor, isTrue);

    // Diğer cihaz oturumu kapatınca gider.
    await api.oturumKapat(s.oturumlar.values.single.id);
    r = await k.senkronize(api);
    expect(r.hata, isNull, reason: r.ozet);
    expect(k.bekleyenSayisi, 0);
    expect(s.yoklamalar.length, 1);
  });

  test('önceki günden açık kalan oturum kapatılıp yenisi açılır', () async {
    final dersId = s.dersVer('BSM335', 'Veri');
    s.ogrenciVer('1', 'Bir');
    await k.senkronize(api);
    await api.oturumAc(dersId, '2026-01-05', baslik: 'Unutulan');
    await k.oturumaYaz(await dersi('BSM335'), await ogr('1'), 1);
    final r = await k.senkronize(api);
    expect(r.hata, isNull, reason: r.ozet);
    expect(k.bekleyenSayisi, 0);
    expect({for (final o in s.oturumlar.values) o.baslik: o.acik}, {'Unutulan': false, 'Başta': true});
  });

  test('401: bekleyenler korunur ve tekrar giriş istenir; token yoksa senkron hiç denenmez', () async {
    await k.dersEkle('X1', 'X');
    api.yetkisizMod = true;
    var r = await k.senkronize(api);
    expect(r.girisGerekli, isTrue);
    expect(k.bekleyenSayisi, 1);

    r = await k.senkronize(ApiClient('http://sahte'));
    expect(r.girisGerekli, isTrue);
    expect(k.bekleyenSayisi, 1);
  });

  test('telefonda aynı ders kodu / öğrenci no ikinci kez eklenemez', () async {
    await k.dersEkle('BSM1', 'A');
    expect(() => k.dersEkle('bsm1', 'B'), throwsA(isA<CakismaHatasi>()));
    await k.ogrenciKaydet('1', 'A', null);
    expect(() => k.ogrenciKaydet('1', 'B', null), throwsA(isA<CakismaHatasi>()));
  });

  test('derse ekle sonra çıkar (gönderilmeden): ikisi birbirini götürür', () async {
    final d = await k.dersEkle('BSM2', 'A');
    await k.ogrenciKaydet('1', 'A', null);
    final once = k.bekleyenSayisi;
    await k.derseEkle(d.dersId, '1');
    await k.derstenCikar(d.dersId, '1');
    expect(k.bekleyenSayisi, once);
  });
}
