import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/api/api_client.dart';
import 'package:pomegranate_mobile/db/yerel_db.dart';
import 'package:pomegranate_mobile/models/models.dart';
import 'package:pomegranate_mobile/sync/sync_uzak.dart';

class SahteOturum {
  SahteOturum(this.id, this.tarih, {this.acik = true, this.kapanis});
  final int id;
  final String tarih;
  bool acik;
  DateTime? kapanis;
  final Map<String, DateTime> kayitlar = {};
}

/// Oturum destekli backend'i (backend-update2) taklit eden sahte API.
class SahteOturumApi extends ApiClient {
  SahteOturumApi({this.destek = true, this.kayitli = const {}, this.baglantiYok = false, this.dersYok = false})
      : super('http://oturum-${_sayac++}');
  static int _sayac = 0;
  final bool destek, baglantiYok, dersYok;
  final Set<String> kayitli; // derse kayıtlı öğrenciler (boşsa herkes kabul)
  final oturumlarListe = <SahteOturum>[];
  final cagrilar = <String>[];
  final eskiBulk = <List<String>>[];
  int _id = 100;

  SahteOturum ekle(String tarih, {bool acik = true, DateTime? kapanis}) {
    final o = SahteOturum(++_id, tarih, acik: acik, kapanis: kapanis);
    oturumlarListe.add(o);
    return o;
  }

  void _kontrol() {
    if (baglantiYok) throw ApiException('Sunucuya bağlanılamadı', baglanti: true);
    if (dersYok) throw ApiException('Ders bulunamadı (ID: 1)', durumKodu: 404);
  }

  @override
  Future<void> destekYokla() async {
    if (baglantiYok) throw ApiException('Sunucuya bağlanılamadı', baglanti: true);
    if (!destek) throw ApiException('Hata 404', durumKodu: 404);
  }

  @override
  Future<OturumBilgi?> aktifOturum(int dersId) async {
    _kontrol();
    cagrilar.add('aktif');
    final a = oturumlarListe.where((o) => o.acik).firstOrNull;
    return a == null ? null : OturumBilgi(oturumId: a.id, tarih: a.tarih, acik: true);
  }

  @override
  Future<List<OturumBilgi>> oturumlar(int dersId) async {
    _kontrol();
    cagrilar.add('liste');
    return [
      for (final o in oturumlarListe.reversed) OturumBilgi(oturumId: o.id, tarih: o.tarih, acik: o.acik),
    ];
  }

  @override
  Future<OturumBilgi> oturumAc(int dersId, String tarih, {String? baslik}) async {
    _kontrol();
    if (oturumlarListe.any((o) => o.acik)) throw ApiException('Bu derste zaten açık bir oturum var', durumKodu: 409);
    cagrilar.add('ac $tarih');
    final o = ekle(tarih);
    return OturumBilgi(oturumId: o.id, tarih: o.tarih, acik: true);
  }

  @override
  Future<void> oturumKapat(int oturumId) async {
    _kontrol();
    cagrilar.add('kapat $oturumId');
    final o = oturumlarListe.firstWhere((o) => o.id == oturumId);
    if (o.acik) {
      o.acik = false;
      o.kapanis = DateTime.now();
    }
  }

  @override
  Future<Map<String, (String, String)>> oturumaTopluYoklama(int oturumId, List<(String, DateTime)> kayitlar) async {
    _kontrol();
    cagrilar.add('bulk $oturumId');
    final o = oturumlarListe.firstWhere((o) => o.id == oturumId);
    final m = <String, (String, String)>{};
    for (final (no, zaman) in kayitlar) {
      if (!o.acik && o.kapanis != null && zaman.isAfter(o.kapanis!.add(const Duration(minutes: 3)))) {
        m[no] = ('session_closed', 'Çekim zamanı oturum kapanış zamanından sonra.');
      } else if (kayitli.isNotEmpty && !kayitli.contains(no)) {
        m[no] = ('not_enrolled', 'Öğrenci bu derse kayıtlı değil.');
      } else if (o.kayitlar.containsKey(no)) {
        m[no] = ('already_present', 'Öğrenci bu oturumda zaten kayıtlı.');
      } else {
        o.kayitlar[no] = zaman;
        m[no] = ('added', 'Yoklama eklendi.');
      }
    }
    return m;
  }

  // Eski backend yolu (destek = false)
  @override
  Future<int> topluYoklama(int dersId, List<String> ogrenciNolari) async {
    eskiBulk.add(ogrenciNolari);
    return ogrenciNolari.length;
  }

  @override
  Future<List<YoklamaKaydi>> bugunkuYoklama(int dersId) async => [
        for (final l in eskiBulk)
          for (final n in l)
            YoklamaKaydi(
              yoklamaId: 1,
              ogrenciId: 1,
              ogrenciNo: n,
              adSoyad: n,
              dersId: dersId,
              dersKodu: '',
              dersAdi: '',
              tarih: DateTime.now(),
            ),
      ];
}

void main() {
  final simdi = DateTime.now();
  final bugun = isoTarih(simdi);
  final dun = simdi.subtract(const Duration(days: 1));
  final evvelsi = simdi.subtract(const Duration(days: 2));

  YerelYoklama yy(String no, {DateTime? zaman, int dersId = 1}) =>
      YerelYoklama(dersId: dersId, dersKodu: 'X', ogrenciNo: no, adSoyad: no, zaman: zaman ?? simdi);

  test('saat dilimi ofsetli ISO zaman', () {
    final z = isoZamanOfsetli(DateTime(2026, 12, 6, 9, 15, 20));
    expect(z, startsWith('2026-12-06T09:15:20'));
    expect(RegExp(r'[+-]\d\d:\d\d$').hasMatch(z), isTrue);
  });

  test('eski backend (oturum yok): eski bulk_scan yoluna döner', () async {
    final api = SahteOturumApi(destek: false);
    final s = await OturumluSyncUzak(api).gonder([yy('2201'), yy('2202', zaman: dun)]);
    expect(api.eskiBulk, [
      ['2201'],
    ]);
    expect(s.kabul.length, 1);
    expect(s.ertelendi.length, 1); // eski backend'de önceki gün gönderilemez
    expect(OturumluSyncUzak.destekliyor(api.baseUrl), isFalse);
  });

  test('BAYAT OTURUM: dünden açık kalan oturum kapatılır, bugünün kaydı bugünün yeni oturumuna gider', () async {
    final api = SahteOturumApi();
    final eski = api.ekle(isoTarih(dun)); // eski uçların açıp bıraktığı oturum
    eski.kayitlar['2201'] = dun; // dün gelmişti
    final s = await OturumluSyncUzak(api).gonder([yy('2201'), yy('2202')]);
    expect(eski.acik, isFalse);
    expect(eski.kayitlar.keys, ['2201']); // dünkü kayıt silinmedi
    final yeni = api.oturumlarListe.last;
    expect(yeni.tarih, bugun);
    expect(yeni.acik, isTrue); // gün içinde gelecek kayıtlar için açık kalır
    expect(yeni.kayitlar.keys.toSet(), {'2201', '2202'}); // dün gelen bugün de yazıldı
    expect(s.kabul.length, 2);
    expect(api.cagrilar, ['aktif', 'kapat ${eski.id}', 'ac $bugun', 'bulk ${yeni.id}']);
  });

  test('bugünün açık oturumu varsa ona gider; yeni oturum açılmaz, kapatılmaz', () async {
    final api = SahteOturumApi();
    final o = api.ekle(bugun)..kayitlar['2201'] = simdi;
    final s = await OturumluSyncUzak(api).gonder([yy('2201'), yy('2202')]);
    expect(api.oturumlarListe.length, 1);
    expect(o.acik, isTrue);
    expect(s.kabul.length, 2); // 2201 already_present da kabul
    expect(api.cagrilar, ['aktif', 'bulk ${o.id}']);
  });

  test('derse kayıtlı olmayan / bulunamayan öğrenci reddedilir, diğerleri kabul', () async {
    final api = SahteOturumApi(kayitli: {'2201'});
    final s = await OturumluSyncUzak(api).gonder([yy('2201'), yy('9999')]);
    expect(s.kabul.length, 1);
    expect(s.red.values.single, contains('kayıtlı değil'));
  });

  test('ÖNCEKİ GÜN: o günün (kapalı) oturumu varsa kayıt ona çekim zamanıyla gider', () async {
    final api = SahteOturumApi();
    final o = api.ekle(isoTarih(dun), acik: false, kapanis: dun.add(const Duration(hours: 1)));
    final s = await OturumluSyncUzak(api).gonder([yy('2201', zaman: dun)]);
    expect(o.kayitlar.keys, ['2201']);
    expect(s.kabul.length, 1);
    expect(api.oturumlarListe.length, 1); // yeni oturum açılmadı
  });

  test('ÖNCEKİ GÜN: o güne oturum yoksa kısa oturum açılır, gönderilir, kapatılır; sonra bugün', () async {
    final api = SahteOturumApi();
    final s = await OturumluSyncUzak(api).gonder([yy('2201', zaman: evvelsi), yy('2202')]);
    expect(s.kabul.length, 2);
    final gec = api.oturumlarListe.firstWhere((o) => o.tarih == isoTarih(evvelsi));
    expect(gec.acik, isFalse);
    expect(gec.kayitlar.keys, ['2201']);
    final bugunku = api.oturumlarListe.firstWhere((o) => o.tarih == bugun);
    expect(bugunku.acik, isTrue);
    expect(bugunku.kayitlar.keys, ['2202']);
  });

  test('ÖNCEKİ GÜN: oturum kayıttan önce kapanmışsa kısa oturum açılır', () async {
    final api = SahteOturumApi();
    final erken = api.ekle(isoTarih(dun), acik: false, kapanis: dun.subtract(const Duration(hours: 2)));
    final s = await OturumluSyncUzak(api).gonder([yy('2201', zaman: dun)]);
    expect(erken.kayitlar, isEmpty);
    expect(s.kabul.length, 1);
    expect(api.oturumlarListe.length, 2);
    expect(api.oturumlarListe.last.acik, isFalse);
  });

  test('ÖNCEKİ GÜN: derste bugünün açık oturumu varken o güne oturum açılamaz → kayıt bekler (kaybolmaz)', () async {
    final api = SahteOturumApi();
    final b = api.ekle(bugun);
    final s = await OturumluSyncUzak(api).gonder([yy('2201', zaman: dun), yy('2202')]);
    expect(s.ertelendi.length, 1);
    expect(s.kabul.length, 1);
    expect(b.acik, isTrue); // bugünkü oturuma dokunulmadı
    expect(b.kayitlar.keys, ['2202']);
  });

  test('bağlantı yoksa hiçbir şey kabul/red edilmez', () async {
    final api = SahteOturumApi(baglantiYok: true);
    final s = await OturumluSyncUzak(api).gonder([yy('2201')]);
    expect(s.baglantiKoptu, isTrue);
    expect(s.kabul, isEmpty);
    expect(s.red, isEmpty);
  });

  test('ders sunucuda yoksa o dersin kayıtları reddedilir', () async {
    final api = SahteOturumApi(dersYok: true);
    final s = await OturumluSyncUzak(api).gonder([yy('2201')]);
    expect(s.red.values.single, contains('Ders bulunamadı'));
  });

  test('sync sonrası ikinci gün: kendi açtığı dünkü oturum kapanır, bugüne yeni oturum açılır', () async {
    final api = SahteOturumApi();
    final uzak = OturumluSyncUzak(api);
    // 1. gün (oturum yok → açar, açık bırakır)
    await uzak.gonder([yy('2201', zaman: dun)]);
    final birinci = api.oturumlarListe.single;
    expect(birinci.tarih, isoTarih(dun));
    expect(birinci.acik, isFalse); // dünün kaydı geç gönderildi: kısa oturum kapatıldı
    // Bugün
    final s = await uzak.gonder([yy('2201')]);
    expect(s.kabul.length, 1);
    expect(api.oturumlarListe.last.tarih, bugun);
    expect(api.oturumlarListe.last.kayitlar.keys, ['2201']);
  });
}
