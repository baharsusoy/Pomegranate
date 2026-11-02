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

/// false: sync, mevcut endpoint'lerle yapılır (GET /courses, GET /students,
///        GET /attendance/course/{id}/all, POST /attendance/scan).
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

/// GEÇİCİ: Toplu sync endpoint'i yokken mevcut endpoint'lerle sync.
///
/// Kısıt: `POST /attendance/scan` yoklamayı isteğin geldiği güne yazar. Bu yüzden yalnızca
/// bugün alınmış kayıtlar gönderilir; önceki günlerinkiler telefonda bekler ve yeni endpoint
/// gelince doğru tarihleriyle gider. Silinmez, kaybolmaz.
class MevcutEndpointSyncUzak implements SyncUzak {
  MevcutEndpointSyncUzak(this.api);
  final ApiClient api;

  @override
  Future<SyncCekimi> cek() async {
    final sonuc = await Future.wait([api.dersler(), api.ogrenciler()]);
    return SyncCekimi(sonuc[0] as List<Ders>, sonuc[1] as List<Ogrenci>);
  }

  @override
  Future<List<YoklamaKaydi>> gecmis(int dersId) => api.dersGecmisi(dersId);

  @override
  Future<GonderimSonucu> gonder(List<YerelYoklama> kayitlar) async {
    final s = GonderimSonucu();
    for (final y in kayitlar) {
      if (!y.bugun) {
        s.ertelendi.add(y.id);
        continue;
      }
      try {
        await api.yoklamaAl(y.dersId, y.ogrenciNo); // success ya da ignored: ikisi de kayıtlı demek
        s.kabul.add(y.id);
      } on ApiException catch (e) {
        if (e.baglanti) {
          s.baglantiKoptu = true;
          break;
        }
        s.red[y.id] = e.message;
      }
    }
    return s;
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
