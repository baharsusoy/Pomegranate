import '../api/api_client.dart';
import '../db/yerel_db.dart';
import '../models/models.dart';

// =====================================================================================
//  SUNUCU TARAFI SYNC ENDPOINT'LERİ GELİNCE DEĞİŞECEK YERLER
//
//  1. Bu dosyada [yeniSyncEndpointleriVar] → true.
//  2. api/api_client.dart içindeki `syncCek()` ve `syncGonder()`: URL'leri ve JSON alan
//     adlarını backend'deki gerçek endpoint'lere göre düzelt (şu an varsayım).
//
//  Başka hiçbir dosyaya (ekranlar, kuyruk, veritabanı) dokunmak gerekmez.
// =====================================================================================

/// false: sync, şu anki endpoint'lerle yapılır (GET /courses, GET /students,
///        GET /courses/{id}/students, GET /attendance/course/{id}/all; gönderim [OturumluSyncUzak]).
/// true : backend'deki toplu sync endpoint'leri (/sync/pull, /sync/push — henüz yok) kullanılır.
const bool yeniSyncEndpointleriVar = false;

/// Sync'in sunucu tarafı. Ekranlar ve kuyruk yalnızca bunu bilir.
abstract class SyncUzak {
  /// Sunucudaki dersler ve öğrenciler (yüz vektörleriyle).
  Future<SyncCekimi> cek();

  /// Bekleyen yoklamaları gönderir. Hangileri kabul edildi, hangileri reddedildi döner.
  Future<GonderimSonucu> gonder(List<YerelYoklama> kayitlar);

  /// Bir dersin sunucudaki tüm yoklama geçmişi (telefondaki listeler ve rapor için).
  Future<List<YoklamaKaydi>> gecmis(int dersId);

  /// Derse kayıtlı öğrencilerin numaraları. Sunucuda bu özellik yoksa (eski backend) null.
  Future<List<String>?> dersOgrencileri(int dersId);

  factory SyncUzak(ApiClient api) => yeniSyncEndpointleriVar ? TopluSyncUzak(api) : OturumluSyncUzak(api);
}

class SyncCekimi {
  SyncCekimi(this.dersler, this.ogrenciler);
  final List<Ders> dersler;
  final List<Ogrenci> ogrenciler;
}

class GonderimSonucu {
  /// Sunucunun kaydettiği (ya da zaten olan) yoklamaların id'leri.
  final Set<String> kabul = {};

  /// Sunucunun reddettiği yoklamalar: id → sebep. Tekrar denenmez.
  final Map<String, String> red = {};

  /// Bu yöntemle şimdilik gönderilemeyenler (ör. önceki günün kaydı). Telefonda bekler.
  final Set<String> ertelendi = {};

  /// Yarıda bağlantı koptu: kalanlar bir sonraki sync'te denenir.
  bool baglantiKoptu = false;
}

/// Şu anki backend'le sync.
///
/// Gönderim: bekleyen yoklamalar ders başına tek istekte `POST /attendance/bulk_scan` ile gider.
/// `bulk_scan` hangi kaydı atladığını söylemediği için ardından `GET /attendance/{dersId}` ile
/// bugünkü liste alınır; listede olmayanlar "reddedildi" sayılır, kayıp sessiz kalmaz.
/// Sunucuda `bulk_scan` yoksa (eski backend) tek tek `POST /attendance/scan`'e dönülür.
///
/// Kısıt: iki endpoint de yoklamayı isteğin geldiği güne yazar. Bu yüzden yalnızca bugün alınmış
/// kayıtlar gönderilir; önceki günlerinkiler telefonda bekler. Silinmez, kaybolmaz.
class MevcutEndpointSyncUzak implements SyncUzak {
  MevcutEndpointSyncUzak(this.api);
  final ApiClient api;

  /// Bu oturumda bulk_scan'i olmadığı anlaşılan sunucu adresleri (adres değişirse yeniden denenir).
  static final Set<String> _bulkYokSunucular = {};
  bool get _bulkYok => _bulkYokSunucular.contains(api.baseUrl);

  @override
  Future<SyncCekimi> cek() async {
    final sonuc = await Future.wait([api.dersler(), api.ogrenciler()]);
    return SyncCekimi(sonuc[0] as List<Ders>, sonuc[1] as List<Ogrenci>);
  }

  @override
  Future<List<YoklamaKaydi>> gecmis(int dersId) => api.dersGecmisi(dersId);

  @override
  Future<List<String>?> dersOgrencileri(int dersId) async {
    try {
      return await api.dersOgrencileri(dersId);
    } on ApiException catch (e) {
      if (e.endpointYok) return null;
      rethrow;
    }
  }

  @override
  Future<GonderimSonucu> gonder(List<YerelYoklama> kayitlar) async {
    final s = GonderimSonucu();
    final dersBasina = <int, List<YerelYoklama>>{};
    for (final y in kayitlar) {
      if (y.bugun) {
        (dersBasina[y.dersId] ??= []).add(y);
      } else {
        s.ertelendi.add(y.id);
      }
    }
    for (final e in dersBasina.entries) {
      if (_bulkYok || !await _toplu(e.key, e.value, s)) {
        await _tekTek(e.value, s);
      }
      if (s.baglantiKoptu) break;
    }
    return s;
  }

  /// bulk_scan ile gönderir ve sonucu doğrular. Sunucuda bulk_scan yoksa false döner.
  Future<bool> _toplu(int dersId, List<YerelYoklama> l, GonderimSonucu s) async {
    try {
      await api.topluYoklama(dersId, [for (final y in l) y.ogrenciNo]);
    } on ApiException catch (e) {
      if (e.baglanti) {
        s.baglantiKoptu = true;
        return true;
      }
      if (e.endpointYok) {
        _bulkYokSunucular.add(api.baseUrl);
        return false;
      }
      for (final y in l) {
        s.red[y.id] = e.message; // ör. "Ders bulunamadı!"
      }
      return true;
    }
    // Hangi öğrenciler gerçekten kaydedildi?
    final Set<String> sunucuda;
    try {
      sunucuda = {for (final k in await api.bugunkuYoklama(dersId)) k.ogrenciNo};
    } on ApiException catch (e) {
      // Doğrulanamadı: kayıtlar telefonda bekler; tekrar gönderilmeleri zararsız (aynı gün çift kayıt açılmaz).
      if (e.baglanti) s.baglantiKoptu = true;
      return true;
    }
    for (final y in l) {
      if (sunucuda.contains(y.ogrenciNo)) {
        s.kabul.add(y.id);
      } else {
        s.red[y.id] = 'Sunucu kaydetmedi (öğrenci silinmiş ya da derse kayıtlı değil)';
      }
    }
    return true;
  }

  /// Eski yöntem: her yoklama ayrı POST /attendance/scan.
  Future<void> _tekTek(List<YerelYoklama> l, GonderimSonucu s) async {
    for (final y in l) {
      try {
        await api.yoklamaAl(y.dersId, y.ogrenciNo); // success ya da ignored: ikisi de kayıtlı demek
        s.kabul.add(y.id);
      } on ApiException catch (e) {
        if (e.baglanti) {
          s.baglantiKoptu = true;
          return;
        }
        s.red[y.id] = e.message;
      }
    }
  }
}

/// Oturum destekli backend'le gönderim (backend-update2). Sunucuda bu özellik yoksa
/// [MevcutEndpointSyncUzak]'a döner. Çekim (ders/öğrenci/geçmiş) değişmedi.
///
/// Neden: eski `/attendance/scan` ve `bulk_scan` uçları açık oturum yoksa o gün için oturum açıyor
/// ama kimse kapatmıyor. Ertesi gün aynı (dünkü) oturum kullanılıyor: yoklama dünün tarihine
/// yazılıyor, dün gelen öğrenci "zaten var" sayılıp bugün hiç yazılmıyor. Bu sınıf:
/// * Tarihi bugünden önce olan açık oturumu (bayat) kapatır. Kayıtlar silinmez; kapalı oturum
///   çekim zamanı kapanıştan önce olan kayıtları yine kabul eder.
/// * Bugünün kayıtlarını bugünün açık oturumuna gönderir (yoksa açar ve açık bırakır: gün içinde
///   gelecek kayıtlar da oraya gitsin; ertesi günün ilk gönderiminde kapanır).
/// * Önceki günlerin kayıtlarını (telefonda bekleyen) o günün oturumuna gönderir; o güne oturum
///   yoksa kısa bir oturum açar, gönderir, kapatır. Derste o an başka bir açık oturum varsa
///   (ör. bugünkü) o kayıtlar bekler, sonra denenir.
/// * Her kayıt çekim zamanıyla (saat dilimi ofsetli) gider; sonuç öğrenci öğrenci okunur.
class OturumluSyncUzak implements SyncUzak {
  OturumluSyncUzak(this.api) : _eski = MevcutEndpointSyncUzak(api);
  final ApiClient api;
  final MevcutEndpointSyncUzak _eski;

  static const bugunBaslik = 'Gezici yoklama (telefon)';
  static const gecBaslik = 'Geç gönderim (telefon)';

  /// Sunucu adresi → oturum destekli mi (bu çalışmada bir kez yoklanır).
  static final Map<String, bool> _destek = {};

  /// null: henüz bilinmiyor.
  static bool? destekliyor(String baseUrl) => _destek[baseUrl];

  @override
  Future<SyncCekimi> cek() => _eski.cek();

  @override
  Future<List<YoklamaKaydi>> gecmis(int dersId) => _eski.gecmis(dersId);

  @override
  Future<List<String>?> dersOgrencileri(int dersId) => _eski.dersOgrencileri(dersId);

  Future<bool> _destekVar() async {
    final d = _destek[api.baseUrl];
    if (d != null) return d;
    try {
      await api.destekYokla();
      return _destek[api.baseUrl] = true;
    } on ApiException catch (e) {
      if (e.endpointYok) return _destek[api.baseUrl] = false;
      rethrow;
    }
  }

  @override
  Future<GonderimSonucu> gonder(List<YerelYoklama> kayitlar) async {
    if (kayitlar.isEmpty) return GonderimSonucu();
    final bool destek;
    try {
      destek = await _destekVar();
    } on ApiException catch (e) {
      final s = GonderimSonucu();
      if (e.baglanti) {
        s.baglantiKoptu = true;
      } else {
        s.ertelendi.addAll(kayitlar.map((y) => y.id));
      }
      return s;
    }
    if (!destek) return _eski.gonder(kayitlar);

    final s = GonderimSonucu();
    final dersGun = <int, Map<String, List<YerelYoklama>>>{};
    for (final y in kayitlar) {
      ((dersGun[y.dersId] ??= {})[isoTarih(y.zaman)] ??= []).add(y);
    }
    for (final e in dersGun.entries) {
      try {
        await _dersGonder(e.key, e.value, s);
      } on ApiException catch (h) {
        final kalan = [
          for (final l in e.value.values)
            for (final y in l)
              if (!s.kabul.contains(y.id) && !s.red.containsKey(y.id) && !s.ertelendi.contains(y.id)) y,
        ];
        if (h.baglanti) {
          s.baglantiKoptu = true;
          break;
        }
        if (h.durumKodu == 404) {
          for (final y in kalan) {
            s.red[y.id] = h.message; // ör. ders sunucuda silinmiş
          }
        } else {
          s.ertelendi.addAll(kalan.map((y) => y.id)); // beklenmeyen hata: kayıp yok, sonra denenir
        }
      }
    }
    return s;
  }

  Future<void> _dersGonder(int dersId, Map<String, List<YerelYoklama>> gunler, GonderimSonucu s) async {
    final bugun = isoTarih(DateTime.now());
    var acik = await api.aktifOturum(dersId);
    if (acik != null && acik.tarih.compareTo(bugun) < 0) {
      await api.oturumKapat(acik.oturumId); // bayat oturum: kayıtlar silinmez
      acik = null;
    }
    List<OturumBilgi>? liste;
    // Önce eski günler (kısa oturum açabilmek için derste açık oturum olmamalı), en son bugün.
    for (final gun in gunler.keys.toList()..sort()) {
      final l = gunler[gun]!;
      if (gun == bugun) {
        acik ??= await api.oturumAc(dersId, bugun, baslik: bugunBaslik);
        if (acik.tarih != bugun) {
          s.ertelendi.addAll(l.map((y) => y.id)); // başka bir güne açılmış oturum: ona dokunma
          continue;
        }
        final kapali = await _gonderOturuma(acik.oturumId, l, s);
        for (final y in kapali) {
          s.red[y.id] = 'Oturum kapatılmış';
        }
        continue;
      }
      // Önceki bir gün: o günün oturumu varsa ona (kapalıysa bile, çekim zamanı kapanıştan önceyse kabul).
      liste ??= await api.oturumlar(dersId);
      final o = liste.where((x) => x.tarih == gun).firstOrNull;
      var kalan = l;
      if (o != null) {
        kalan = await _gonderOturuma(o.oturumId, l, s);
        if (kalan.isEmpty) continue;
      }
      if (acik != null) {
        s.ertelendi.addAll(kalan.map((y) => y.id)); // derste açık oturum var; sonra denenir
        continue;
      }
      final yeni = await api.oturumAc(dersId, gun, baslik: gecBaslik);
      try {
        final yine = await _gonderOturuma(yeni.oturumId, kalan, s);
        for (final y in yine) {
          s.red[y.id] = 'Oturum kapatılmış';
        }
      } finally {
        await api.oturumKapat(yeni.oturumId);
      }
      liste = null; // yeni oturum listeye girdi
    }
  }

  /// Kayıtları oturuma gönderir; sonucu [s]'ye yazar. "session_closed" dönenleri geri verir.
  Future<List<YerelYoklama>> _gonderOturuma(int oturumId, List<YerelYoklama> l, GonderimSonucu s) async {
    final sonuc = await api.oturumaTopluYoklama(oturumId, [for (final y in l) (y.ogrenciNo, y.zaman)]);
    final kapali = <YerelYoklama>[];
    for (final y in l) {
      final r = sonuc[y.ogrenciNo];
      switch (r?.$1) {
        case 'added' || 'already_present':
          s.kabul.add(y.id);
        case 'not_enrolled' || 'not_found':
          s.red[y.id] = r!.$2.isEmpty ? 'Sunucu reddetti' : r.$2;
        case 'session_closed':
          kapali.add(y);
        default:
          s.ertelendi.add(y.id); // sonuç yok: kayıp olmasın, sonra denenir
      }
    }
    return kapali;
  }
}

/// Backend'deki toplu sync endpoint'leriyle sync (bkz. ApiClient.syncCek / syncGonder).
class TopluSyncUzak implements SyncUzak {
  TopluSyncUzak(this.api);
  final ApiClient api;

  @override
  Future<SyncCekimi> cek() async {
    final (dersler, ogrenciler) = await api.syncCek();
    return SyncCekimi(dersler, ogrenciler);
  }

  @override
  Future<List<YoklamaKaydi>> gecmis(int dersId) => api.dersGecmisi(dersId);

  @override
  Future<List<String>?> dersOgrencileri(int dersId) => MevcutEndpointSyncUzak(api).dersOgrencileri(dersId);

  @override
  Future<GonderimSonucu> gonder(List<YerelYoklama> kayitlar) async {
    final s = GonderimSonucu();
    if (kayitlar.isEmpty) return s;
    try {
      final (kabul, red) = await api.syncGonder(kayitlar);
      s.kabul.addAll(kabul);
      s.red.addAll(red);
    } on ApiException catch (e) {
      if (!e.baglanti) rethrow;
      s.baglantiKoptu = true;
    }
    return s;
  }
}
