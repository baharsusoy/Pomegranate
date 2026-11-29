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
///        GET /courses/{id}/students, GET /attendance/course/{id}/all, POST /attendance/bulk_scan).
/// true : backend'deki toplu sync endpoint'leri kullanılır.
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

  factory SyncUzak(ApiClient api) => yeniSyncEndpointleriVar ? TopluSyncUzak(api) : MevcutEndpointSyncUzak(api);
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
