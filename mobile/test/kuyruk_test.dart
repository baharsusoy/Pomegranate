import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/api/api_client.dart';
import 'package:pomegranate_mobile/face/face_service.dart';
import 'package:pomegranate_mobile/kuyruk.dart';
import 'package:pomegranate_mobile/models/models.dart';
import 'package:pomegranate_mobile/sync/sync_uzak.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Sunucu yerine geçen sahte sync: çağrıları kaydeder, istenen sonucu döner.
class SahteUzak implements SyncUzak {
  SahteUzak({
    this.dersler = const [],
    this.ogrenciler = const [],
    this.baglantiYok = false,
    this.reddet = const {},
    this.sunucuGecmisi = const {},
    this.kayitlar,
  });
  final Map<int, List<String>>? kayitlar; // null: sunucuda derse kayıt özelliği yok

  @override
  Future<List<String>?> dersOgrencileri(int dersId) async => kayitlar == null ? null : (kayitlar![dersId] ?? []);
  final List<Ders> dersler;
  final List<Ogrenci> ogrenciler;
  final bool baglantiYok;
  final Set<String> reddet; // bu öğrenci numaraları reddedilir
  final Map<int, List<YoklamaKaydi>> sunucuGecmisi;
  final gonderilenler = <YerelYoklama>[];

  @override
  Future<List<YoklamaKaydi>> gecmis(int dersId) async => sunucuGecmisi[dersId] ?? [];

  @override
  Future<SyncCekimi> cek() async {
    if (baglantiYok) throw ApiException('Sunucuya bağlanılamadı', baglanti: true);
    return SyncCekimi(dersler, ogrenciler);
  }

  @override
  Future<GonderimSonucu> gonder(List<YerelYoklama> kayitlar) async {
    final s = GonderimSonucu();
    for (final y in kayitlar) {
      gonderilenler.add(y);
      if (reddet.contains(y.ogrenciNo)) {
        s.red[y.id] = 'Öğrenci bulunamadı';
      } else {
        s.kabul.add(y.id);
      }
    }
    return s;
  }
}

/// MevcutEndpointSyncUzak'ın bulk_scan mantığını denemek için sahte API.
class SahteApi extends ApiClient {
  SahteApi({this.bulkVar = true, this.bulkHata, this.kaydedilmeyen = const {}}) : super('http://sahte-${_sayac++}');
  static int _sayac = 0; // her sahte sunucu ayrı adres
  final bool bulkVar;
  final ApiException? bulkHata;
  final Set<String> kaydedilmeyen; // sunucunun sessizce atladığı öğrenciler
  final bulkCagrilari = <List<String>>[];
  final tekTekCagrilari = <String>[];
  final _sunucuda = <String>{};

  @override
  Future<int> topluYoklama(int dersId, List<String> ogrenciNolari) async {
    if (!bulkVar) throw ApiException('Not Found', durumKodu: 404);
    if (bulkHata != null) throw bulkHata!;
    bulkCagrilari.add(ogrenciNolari);
    final eklenen = ogrenciNolari.where((n) => !kaydedilmeyen.contains(n));
    _sunucuda.addAll(eklenen);
    return eklenen.length;
  }

  @override
  Future<TaramaSonucu> yoklamaAl(int dersId, String ogrenciNo) async {
    tekTekCagrilari.add(ogrenciNo);
    if (kaydedilmeyen.contains(ogrenciNo)) throw ApiException('Öğrenci bulunamadı');
    _sunucuda.add(ogrenciNo);
    return TaramaSonucu(TaramaDurumu.success, 'ok');
  }

  @override
  Future<List<YoklamaKaydi>> bugunkuYoklama(int dersId) async => [
        for (final n in _sunucuda)
          YoklamaKaydi(
            yoklamaId: 1, ogrenciId: 1, ogrenciNo: n, adSoyad: n, dersId: dersId,
            dersKodu: '', dersAdi: '', tarih: DateTime.now(),
          ),
      ];
}

void main() {
  sqfliteFfiInit();
  final ders = Ders(dersId: 1, dersKodu: 'BSM301', dersAdi: 'İşletim Sistemleri');
  final ali = Ogrenci(ogrenciId: 7, ogrenciNo: '2201', adSoyad: 'Ali Kaya');
  final api = ApiClient('http://127.0.0.1:1');
  final k = YoklamaKuyrugu.instance;

  Future<void> temizAc([Map<String, Object> prefs = const {}]) async {
    SharedPreferences.setMockInitialValues(prefs);
    await k.yukle(factory: databaseFactoryFfi, yol: inMemoryDatabasePath);
  }

  test('kuyruk: aynı gün aynı öğrenci bir kez eklenir, veritabanında durur', () async {
    await temizAc();
    expect(await k.ekle(ders, ali), isTrue);
    expect(await k.ekle(ders, ali), isFalse);
    expect(k.bekleyenSayisi(1), 1);
    expect(k.kuyrukta(1, '2201'), isTrue);
    final satirlar = await k.db.bekleyenler();
    expect(satirlar.single.ogrenciNo, '2201');
    expect(satirlar.single.id, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
  });

  test('sync: önce çeker (ders/öğrenci telefona yazılır), sonra bekleyenleri gönderir', () async {
    await temizAc();
    await k.ekle(ders, ali);
    final uzak = SahteUzak(dersler: [ders], ogrenciler: [ali]);
    final r = await k.senkronize(api, uzak: uzak);
    expect(r.hata, isNull);
    expect(r.dersSayisi, 1);
    expect(r.gonderilen, 1);
    expect(k.hepsi, isEmpty);
    expect(k.sonSync, isNotNull);
    expect((await k.db.dersler()).single.dersKodu, 'BSM301');
    expect((await k.db.ogrenciler()).single.adSoyad, 'Ali Kaya');
    // İkinci sync'te gönderilecek bir şey kalmamış olmalı.
    final r2 = await k.senkronize(api, uzak: uzak);
    expect(r2.gonderilen, 0);
    expect(uzak.gonderilenler.length, 1);
  });

  test('sync: bağlantı yoksa hiçbir şey kaybolmaz', () async {
    await temizAc();
    await k.ekle(ders, ali);
    final r = await k.senkronize(api, uzak: SahteUzak(baglantiYok: true));
    expect(r.hata, isNotNull);
    expect(r.basarili, isFalse);
    expect(k.hepsi.length, 1);
    expect(k.sonSync, isNull);
  });

  test('sync: sunucunun reddettiği kayıt ayrılır, tekrar denenmez', () async {
    await temizAc();
    final veli = Ogrenci(ogrenciId: 8, ogrenciNo: '2202', adSoyad: 'Veli Can');
    await k.ekle(ders, ali);
    await k.ekle(ders, veli);
    final uzak = SahteUzak(reddet: {'2202'});
    final r = await k.senkronize(api, uzak: uzak);
    expect(r.gonderilen, 1);
    expect(r.reddedilen, 1);
    expect(k.hepsi, isEmpty);
    expect(k.reddedilen.single.ogrenciNo, '2202');
    expect(k.reddedilen.single.hata, 'Öğrenci bulunamadı');
    await k.senkronize(api, uzak: uzak);
    expect(uzak.gonderilenler.length, 2);
    await k.reddedilenleriSil();
    expect(k.reddedilen, isEmpty);
  });

  test('geçici sync (mevcut endpoint\'ler): önceki günün kaydı gönderilmez, telefonda bekler', () async {
    await temizAc();
    await k.ekle(ders, ali, zaman: DateTime.now().subtract(const Duration(days: 1)));
    expect(k.gunuGecmis.length, 1);
    final s = await MevcutEndpointSyncUzak(api).gonder(k.hepsi);
    expect(s.ertelendi.length, 1);
    expect(s.kabul, isEmpty);
    expect(s.baglantiKoptu, isFalse);
    await k.gunuGecmisleriSil();
    expect(k.hepsi, isEmpty);
  });

  test('yoklama listesinden silinen öğrenci o günün oturumlarından da çıkar, tekrar yazılabilir', () async {
    await temizAc();
    final veli = Ogrenci(ogrenciId: 8, ogrenciNo: '2202', adSoyad: 'Veli Can');
    final dun = DateTime.now().subtract(const Duration(days: 1));
    await k.oturumEkle(ders, ali, 1);
    await k.oturumEkle(ders, ali, 2);
    await k.oturumEkle(ders, veli, 1);
    await k.oturumEkle(ders, ali, 1, zaman: dun); // dünkü oturum kaydı kalmalı
    await k.ekle(ders, ali);
    expect(await k.oturumSayilari(ders.dersId, DateTime.now()), {1: 2, 2: 1});

    final kayit = (await k.kayitlar(dersId: ders.dersId, ogrenciNo: ali.ogrenciNo, gun: DateTime.now())).single;
    await k.kayitSil(api, kayit); // telefondaki kayıt: sunucuya gitmez

    expect(await k.oturumSayilari(ders.dersId, DateTime.now()), {1: 1}); // yalnızca Veli kaldı
    expect(await k.oturumdakiler(ders.dersId, DateTime.now(), 1), {'2202'});
    expect(await k.oturumdakiler(ders.dersId, dun, 1), {'2201'});
    expect(await k.oturumEkle(ders, ali, 1), isTrue); // yeniden taranınca yazılır
    expect(await k.ekle(ders, ali), isTrue);
  });

  test('eski günler: sunucu yoklanmadan önce ve oturum destekli backend\'de gönderilebilir sayılır', () async {
    await temizAc();
    expect(k.eskilerGonderilebilir, isTrue); // bilinmiyor: bir kez denenir
  });

  test('eski sürümün SharedPreferences kuyruğu SQLite\'a taşınır', () async {
    await temizAc({
      'kuyruk_v1': [
        '{"dersId":1,"dersKodu":"BSM301","ogrenciNo":"2201","adSoyad":"Ali Kaya","zaman":"${DateTime.now().toIso8601String()}"}',
      ],
      'ogrenci_onbellek_v1': '[{"ogrenciId":7,"ogrenciNo":"2201","ogrenciAdSoyad":"Ali Kaya","ogrenciYuzVeri":null}]',
    });
    expect(k.hepsi.single.adSoyad, 'Ali Kaya');
    expect((await k.onbellektekiOgrenciler())!.single.ogrenciNo, '2201');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('kuyruk_v1'), isNull);
  });

  YoklamaKaydi sunucuKaydi(int id, Ogrenci o, DateTime t) => YoklamaKaydi(
        yoklamaId: id,
        ogrenciId: o.ogrenciId,
        ogrenciNo: o.ogrenciNo,
        adSoyad: o.adSoyad,
        dersId: ders.dersId,
        dersKodu: ders.dersKodu,
        dersAdi: ders.dersAdi,
        tarih: DateTime(t.year, t.month, t.day),
      );

  test('önce telefon: sync geçmişi de indirir; listeler sunucusuz okunur', () async {
    await temizAc();
    final dun = DateTime.now().subtract(const Duration(days: 1));
    await k.senkronize(api,
        uzak: SahteUzak(dersler: [ders], ogrenciler: [ali], sunucuGecmisi: {
          1: [sunucuKaydi(50, ali, dun)],
        }));
    expect(k.hicSenkronizeEdilmedi, isFalse);
    // Artık sunucu yok: her şey telefondan.
    expect((await k.dersler()).single.dersKodu, 'BSM301');
    expect((await k.ogrenci('2201'))!.adSoyad, 'Ali Kaya');
    final hepsi = await k.kayitlar(dersId: 1);
    expect(hepsi.single.yoklamaId, 50);
    expect(hepsi.single.bekliyor, isFalse);
    expect(await k.kayitlar(dersId: 1, gun: DateTime.now()), isEmpty);
    expect((await k.kayitlar(ogrenciNo: '2201')).length, 1);
  });

  test('önce telefon: bekleyen kayıt listede görünür, gönderilip sunucudan dönünce tekrarlanmaz', () async {
    await temizAc();
    await k.senkronize(api, uzak: SahteUzak(dersler: [ders], ogrenciler: [ali]));
    expect(await k.bugunVar(1, '2201'), isFalse);

    await k.ekle(ders, ali); // kiosk: sunucu yok
    var bugun = await k.kayitlar(dersId: 1, gun: DateTime.now());
    expect(bugun.single.bekliyor, isTrue);
    expect(bugun.single.yerel, isTrue);
    expect(await k.bugunVar(1, '2201'), isTrue);

    // Sadece push (geçmiş henüz çekilmedi): kayıt listede kalır ama artık "bekliyor" değil.
    await k.db.gonderildiIsaretle(k.hepsi.map((y) => y.id));
    bugun = await k.kayitlar(dersId: 1, gun: DateTime.now());
    expect(bugun.single.bekliyor, isFalse);

    // Sunucu geçmişinde de görününce tek kayıt kalır (sunucudaki).
    await k.senkronize(api,
        uzak: SahteUzak(dersler: [ders], ogrenciler: [ali], sunucuGecmisi: {
          1: [sunucuKaydi(77, ali, DateTime.now())],
        }));
    bugun = await k.kayitlar(dersId: 1, gun: DateTime.now());
    expect(bugun.single.yoklamaId, 77);
    expect(bugun.single.yerel, isFalse);
  });

  test('önce telefon: telefonda bekleyen kayıt sunucusuz silinebilir', () async {
    await temizAc();
    await k.senkronize(api, uzak: SahteUzak(dersler: [ders], ogrenciler: [ali]));
    await k.ekle(ders, ali);
    final kayit = (await k.kayitlar(dersId: 1)).single;
    await k.kayitSil(ApiClient('http://127.0.0.1:1'), kayit); // sunucuya gitmez
    expect(await k.kayitlar(dersId: 1), isEmpty);
    expect(k.hepsi, isEmpty);
  });

  test('sunucuda silinen ders telefondan da kalkar (geçmişiyle)', () async {
    await temizAc();
    await k.senkronize(api,
        uzak: SahteUzak(dersler: [ders], ogrenciler: [ali], sunucuGecmisi: {
          1: [sunucuKaydi(5, ali, DateTime.now())],
        }));
    expect(await k.kayitlar(), isNotEmpty);
    await k.senkronize(api, uzak: SahteUzak(ogrenciler: [ali]));
    expect(await k.dersler(), isEmpty);
    expect(await k.kayitlar(), isEmpty);
  });

  YerelYoklama yy(String no, {int dersId = 1, DateTime? zaman}) =>
      YerelYoklama(dersId: dersId, dersKodu: 'X', ogrenciNo: no, adSoyad: no, zaman: zaman ?? DateTime.now());

  test('bulk_scan: ders başına tek istek; sunucunun atladığı kayıt reddedildi sayılır', () async {
    final api = SahteApi(kaydedilmeyen: {'9999'});
    final s = await MevcutEndpointSyncUzak(api).gonder([
      yy('2201'), yy('9999'), yy('3301', dersId: 2),
      yy('2202', zaman: DateTime.now().subtract(const Duration(days: 2))),
    ]);
    expect(api.bulkCagrilari.length, 2); // ders 1 ve ders 2
    expect(api.tekTekCagrilari, isEmpty);
    expect(s.kabul.length, 2);
    expect(s.red.length, 1);
    expect(s.red.values.single, contains('kaydetmedi'));
    expect(s.ertelendi.length, 1); // önceki gün
  });

  test('bulk_scan yoksa (eski backend, 404) tek tek gönderime döner', () async {
    final api = SahteApi(bulkVar: false);
    final s = await MevcutEndpointSyncUzak(api).gonder([yy('2201'), yy('2202')]);
    expect(api.tekTekCagrilari, ['2201', '2202']);
    expect(s.kabul.length, 2);
  });

  test('bulk_scan: ders sunucuda yoksa o dersin kayıtları reddedilir; bağlantı yoksa hiçbiri', () async {
    var s = await MevcutEndpointSyncUzak(SahteApi(bulkHata: ApiException('Ders bulunamadı!', durumKodu: 400)))
        .gonder([yy('2201'), yy('2202')]);
    expect(s.red.length, 2);
    expect(s.red.values.first, 'Ders bulunamadı!');

    s = await MevcutEndpointSyncUzak(SahteApi(bulkHata: ApiException('yok', baglanti: true))).gonder([yy('2201')]);
    expect(s.baglantiKoptu, isTrue);
    expect(s.kabul, isEmpty);
    expect(s.red, isEmpty);
  });

  test('kiosk adayları: derse atanan varsa sadece onlar, yoksa herkes', () async {
    await temizAc();
    final veli = Ogrenci(ogrenciId: 8, ogrenciNo: '2202', adSoyad: 'Veli Can');
    await k.senkronize(api, uzak: SahteUzak(dersler: [ders], ogrenciler: [ali, veli], kayitlar: {}));
    var (l, sadeceKayitli) = await k.kioskAdaylari(1);
    expect(l.length, 2);
    expect(sadeceKayitli, isFalse);

    await k.senkronize(api, uzak: SahteUzak(dersler: [ders], ogrenciler: [ali, veli], kayitlar: {1: ['2202']}));
    (l, sadeceKayitli) = await k.kioskAdaylari(1);
    expect(l.single.ogrenciNo, '2202');
    expect(sadeceKayitli, isTrue);

    // Eski backend (kayıt özelliği yok): telefondaki atamalara dokunulmaz.
    await k.senkronize(api, uzak: SahteUzak(dersler: [ders], ogrenciler: [ali, veli]));
    expect((await k.dersOgrencileri(1)).single.ogrenciNo, '2202');
  });

  test('aynı yüz kontrolü: kendisi hariç en yakın öğrenci', () {
    final v = FaceService.normalize([1, 0, 0]);
    final a = Ogrenci(ogrenciId: 1, ogrenciNo: 'A', adSoyad: 'A', yuzVeri: YuzVektoru([v]).toJsonString());
    final b = Ogrenci(ogrenciId: 2, ogrenciNo: 'B', adSoyad: 'B', yuzVeri: YuzVektoru([FaceService.normalize([0, 1, 0])]).toJsonString());
    expect(FaceService.enYakin(v, [a, b])!.$1.ogrenciNo, 'A');
    expect(FaceService.enYakin(v, [a, b], haricNo: 'A')!.$1.ogrenciNo, 'B');
  });

  test('öğrenci JSON gidiş-dönüş', () {
    final o = Ogrenci.fromJson(ali.toJson());
    expect(o.adSoyad, 'Ali Kaya');
    expect(o.ogrenciId, 7);
  });
}
