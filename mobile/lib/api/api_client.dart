import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../db/yerel_db.dart';
import '../models/models.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.baglanti = false, this.durumKodu});
  final String message;

  /// true: sunucuya hiç ulaşılamadı (ağ/zaman aşımı). false: sunucu bir hata döndürdü.
  final bool baglanti;

  /// Sunucunun döndürdüğü HTTP kodu (varsa).
  final int? durumKodu;

  /// Bu sunucu sürümünde böyle bir endpoint yok (eski backend): 404 ya da 405.
  bool get endpointYok => durumKodu == 404 || durumKodu == 405;
  @override
  String toString() => message;
}

/// Spring Boot `YoklamaController` (/api) için istemci.
class ApiClient {
  ApiClient(this.baseUrl);

  /// Örn. http://192.168.1.24:8080
  final String baseUrl;

  static const _timeout = Duration(seconds: 8);
  static const _json = {'Content-Type': 'application/json; charset=utf-8'};

  Uri _u(String path, [Map<String, String>? q]) => Uri.parse('$baseUrl/api$path').replace(queryParameters: q);

  Future<dynamic> _send(Future<http.Response> Function() f) async {
    final http.Response r;
    try {
      r = await f().timeout(_timeout);
    } on TimeoutException {
      throw ApiException('Sunucu yanıt vermedi ($baseUrl)', baglanti: true);
    } catch (e) {
      throw ApiException('Sunucuya bağlanılamadı ($baseUrl)', baglanti: true);
    }
    final body = r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    if (r.statusCode >= 400) {
      final msg = body is Map && body['message'] != null ? body['message'].toString() : 'Hata ${r.statusCode}';
      throw ApiException(msg, durumKodu: r.statusCode);
    }
    if (body is Map && body['status'] == 'error') {
      throw ApiException((body['message'] ?? 'Bilinmeyen hata').toString());
    }
    return body;
  }

  // ---------- Dersler ----------
  Future<List<Ders>> dersler() async {
    final b = await _send(() => http.get(_u('/courses')));
    return (b as List).map((e) => Ders.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Ders> dersEkle(String kod, String ad) async {
    final b = await _send(() => http.post(_u('/courses'), headers: _json, body: jsonEncode({'dersKodu': kod, 'dersAdi': ad})));
    return Ders.fromJson((b as Map)['data'] as Map<String, dynamic>);
  }

  /// Not: Eski backend'de yoklama kaydı olan ders foreign key yüzünden silinemeyebilir;
  /// o durumda backend'in mesajı [ApiException] olarak döner.
  Future<dynamic> dersSil(int dersId) => _send(() => http.delete(_u('/courses/$dersId')));

  /// Dersi bağlı yoklama kayıtlarıyla birlikte siler; silinen yoklama sayısını döner.
  ///
  /// Yeni backend bağlı yoklama ve oturumları tek istekte kendisi siler. Eski backend foreign key
  /// yüzünden reddederse eski yönteme dönülür: önce yoklamalar tek tek, sonra ders.
  Future<int> dersSilTumuyle(int dersId) async {
    try {
      final b = await dersSil(dersId);
      return b is Map && b['silinenYoklamaSayisi'] is num ? (b['silinenYoklamaSayisi'] as num).toInt() : 0;
    } on ApiException catch (e) {
      if (e.baglanti) rethrow;
    }
    final kayitlar = await dersGecmisi(dersId);
    for (final k in kayitlar) {
      await yoklamaSil(k.yoklamaId);
    }
    await dersSil(dersId);
    return kayitlar.length;
  }

  // ---------- Öğrenciler ----------
  Future<List<Ogrenci>> ogrenciler() async {
    final b = await _send(() => http.get(_u('/students')));
    return (b as List).map((e) => Ogrenci.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Ogrenci> ogrenci(String no) async {
    final b = await _send(() => http.get(_u('/students/${Uri.encodeComponent(no)}')));
    return Ogrenci.fromJson(b as Map<String, dynamic>);
  }

  Future<Ogrenci> ogrenciKaydet(String no, String adSoyad, YuzVektoru yuz) async {
    final b = await _send(() => http.post(_u('/students/enroll'),
        headers: _json, body: jsonEncode({'ogrenciNo': no, 'adSoyad': adSoyad, 'yuzFotoBase64': yuz.toJsonString()})));
    return Ogrenci.fromJson((b as Map)['data'] as Map<String, dynamic>);
  }

  Future<Ogrenci> ogrenciGuncelle(String no, {String? adSoyad, YuzVektoru? yuz}) async {
    final b = await _send(() => http.put(_u('/students/${Uri.encodeComponent(no)}'),
        headers: _json,
        body: jsonEncode({
          if (adSoyad != null) 'adSoyad': adSoyad,
          if (yuz != null) 'yuzFotoBase64': yuz.toJsonString(),
        })));
    return Ogrenci.fromJson((b as Map)['data'] as Map<String, dynamic>);
  }

  /// Eski uç: silme ogrenciId ile.
  Future<void> ogrenciSil(int ogrenciId) => _send(() => http.delete(_u('/students/$ogrenciId')));

  /// Yeni backend: numarayla silme (id/numara karışmaz); bağlı yoklamaları kendisi siler.
  Future<void> ogrenciSilNo(String ogrenciNo) =>
      _send(() => http.delete(_u('/students/by-no/${Uri.encodeComponent(ogrenciNo)}')));

  /// Öğrenciyi yoklama kayıtlarıyla birlikte siler. Silinen yoklama sayısını döner; yeni backend
  /// sayıyı söylemediği için o yolda null.
  ///
  /// Önce yeni uç (`/students/by-no/{no}`, tek istek) denenir. Sunucuda yoksa (eski backend) eski
  /// yönteme dönülür: önce yoklamalar tek tek, sonra öğrenci.
  Future<int?> ogrenciSilTumuyle(Ogrenci o) async {
    try {
      await ogrenciSilNo(o.ogrenciNo);
      return null;
    } on ApiException catch (e) {
      if (!e.endpointYok) rethrow;
    }
    final kayitlar = await ogrenciGecmisi(o.ogrenciNo);
    for (final k in kayitlar) {
      await yoklamaSil(k.yoklamaId);
    }
    await ogrenciSil(o.ogrenciId);
    return kayitlar.length;
  }

  // ---------- Yoklama ----------
  Future<TaramaSonucu> yoklamaAl(int dersId, String ogrenciNo) async {
    final b = await _send(() =>
        http.post(_u('/attendance/scan'), headers: _json, body: jsonEncode({'dersId': dersId, 'ogrenciNo': ogrenciNo}))) as Map;
    final durum = b['status'] == 'ignored' ? TaramaDurumu.ignored : TaramaDurumu.success;
    return TaramaSonucu(durum, (b['message'] ?? '').toString(), ad: b['studentName'] as String?);
  }

  Future<List<YoklamaKaydi>> _liste(Uri u) async {
    final b = await _send(() => http.get(u));
    return (b as List).map((e) => YoklamaKaydi.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<YoklamaKaydi>> bugunkuYoklama(int dersId) => _liste(_u('/attendance/$dersId'));

  Future<List<YoklamaKaydi>> tarihtekiYoklama(int dersId, DateTime t) =>
      _liste(_u('/attendance/$dersId/date', {'tarih': isoTarih(t)}));

  Future<List<YoklamaKaydi>> dersGecmisi(int dersId) => _liste(_u('/attendance/course/$dersId/all'));

  Future<List<YoklamaKaydi>> ogrenciGecmisi(String no) =>
      _liste(_u('/attendance/student/${Uri.encodeComponent(no)}'));

  Future<void> yoklamaSil(int yoklamaId) => _send(() => http.delete(_u('/attendance/$yoklamaId')));

  // ---------- Derse kayıtlı öğrenciler ----------

  /// GET /courses/{dersId}/students → derse kayıtlı öğrencilerin numaraları.
  Future<List<String>> dersOgrencileri(int dersId) async {
    final b = await _send(() => http.get(_u('/courses/$dersId/students')));
    return (b as List).map((e) => ((e as Map)['ogrenciNo'] ?? '').toString()).where((s) => s.isNotEmpty).toList();
  }

  /// POST /courses/{dersId}/students
  Future<void> derseOgrenciEkle(int dersId, String ogrenciNo) => _send(() => http.post(_u('/courses/$dersId/students'),
      headers: _json, body: jsonEncode({'ogrenciNo': ogrenciNo})));

  /// DELETE /courses/{dersId}/students/{ogrenciNo}
  Future<void> derstenOgrenciCikar(int dersId, String ogrenciNo) =>
      _send(() => http.delete(_u('/courses/$dersId/students/${Uri.encodeComponent(ogrenciNo)}')));

  // ---------- Toplu yoklama ----------

  /// POST /attendance/bulk_scan → bir dersin birden fazla yoklaması tek istekte.
  /// Sunucu tarihi bugüne yazar ve sadece eklenen sayısını döner (hangisinin atlandığını söylemez).
  Future<int> topluYoklama(int dersId, List<String> ogrenciNolari) async {
    final b = await _send(() => http.post(_u('/attendance/bulk_scan'),
        headers: _json, body: jsonEncode({'dersId': dersId, 'ogrenciNoListesi': ogrenciNolari}))) as Map;
    return ((b['eklenenSayisi'] ?? b['addedCount'] ?? 0) as num).toInt();
  }

  // ---------- Yoklama oturumları (oturum destekli backend) ----------

  /// Sunucu oturum destekli yeni backend mi? Bu uç yalnızca orada var; eski backend 404 döner.
  Future<void> destekYokla() => _send(() => http.get(_u('/students/light')));

  /// GET /courses/{dersId}/sessions/active → dersin açık oturumu (yoksa null).
  Future<OturumBilgi?> aktifOturum(int dersId) async {
    final b = await _send(() => http.get(_u('/courses/$dersId/sessions/active')));
    final d = b is Map ? b['data'] : null;
    return d is Map ? OturumBilgi.fromJson(d.cast<String, dynamic>()) : null;
  }

  /// GET /courses/{dersId}/sessions → dersin bütün oturumları (yeniden eskiye).
  Future<List<OturumBilgi>> oturumlar(int dersId) async {
    final b = await _send(() => http.get(_u('/courses/$dersId/sessions')));
    return (b as List).map((e) => OturumBilgi.fromJson((e as Map).cast<String, dynamic>())).toList();
  }

  /// POST /courses/{dersId}/sessions → [tarih] (yyyy-MM-dd) için oturum açar. Derste açık oturum
  /// varsa sunucu 409 döner.
  Future<OturumBilgi> oturumAc(int dersId, String tarih, {String? baslik}) async {
    final b = await _send(() => http.post(_u('/courses/$dersId/sessions'),
        headers: _json, body: jsonEncode({'tarih': tarih, if (baslik != null) 'baslik': baslik}))) as Map;
    return OturumBilgi.fromJson((b['data'] as Map).cast<String, dynamic>());
  }

  /// POST /sessions/{oturumId}/close. Kayıtlar silinmez; kapalı oturum çekim zamanı kapanıştan
  /// (+3 dk) önce olan kayıtları yine kabul eder.
  Future<void> oturumKapat(int oturumId) => _send(() => http.post(_u('/sessions/$oturumId/close')));

  /// POST /sessions/{oturumId}/bulk_scan → {"kayitlar": [{"ogrenciNo", "zaman"}]}.
  /// Öğrenci no → (durum, mesaj) döner. Durum: added, already_present, not_enrolled, not_found,
  /// session_closed.
  Future<Map<String, (String, String)>> oturumaTopluYoklama(int oturumId, List<(String, DateTime)> kayitlar) async {
    final b = await _send(() => http.post(_u('/sessions/$oturumId/bulk_scan'),
        headers: _json,
        body: jsonEncode({
          'kayitlar': [
            for (final (no, zaman) in kayitlar) {'ogrenciNo': no, 'zaman': isoZamanOfsetli(zaman)},
          ],
        }))) as Map;
    return {
      for (final r in ((b['sonuclar'] as List?) ?? []).cast<Map>())
        (r['ogrenciNo'] ?? '').toString(): ((r['durum'] ?? '').toString(), (r['mesaj'] ?? '').toString()),
    };
  }

  // ---------- Toplu sync (TASLAK) ----------
  // Backend'de henüz yok. Endpoint'ler gelince URL'leri ve alan adlarını onlara göre düzelt,
  // sonra sync/sync_uzak.dart içinde `yeniSyncEndpointleriVar = true` yap.

  /// TASLAK · GET /api/sync/pull
  /// Beklenen yanıt: {"dersler": [Ders...], "ogrenciler": [Ogrenci...]}
  /// (Ders ve Ogrenci, GET /courses ve GET /students'taki alan adlarıyla.)
  Future<(List<Ders>, List<Ogrenci>)> syncCek() async {
    final b = await _send(() => http.get(_u('/sync/pull'))) as Map;
    final dersler = (b['dersler'] as List).map((e) => Ders.fromJson(e as Map<String, dynamic>)).toList();
    final ogrenciler = (b['ogrenciler'] as List).map((e) => Ogrenci.fromJson(e as Map<String, dynamic>)).toList();
    return (dersler, ogrenciler);
  }

  /// TASLAK · POST /api/sync/push
  /// Gönderilen: {"yoklamalar": [{"id": "<uuid>", "dersId": 3, "ogrenciNo": "2201", "zaman": "2026-11-01T10:15:00"}]}
  /// Beklenen yanıt: {"kabul": ["<uuid>", ...], "red": [{"id": "<uuid>", "message": "..."}]}
  /// Sunucu aynı id ikinci kez gelirse çift kayıt açmamalı, yine "kabul"de döndürmeli.
  Future<(List<String>, Map<String, String>)> syncGonder(List<YerelYoklama> kayitlar) async {
    final b = await _send(() => http.post(_u('/sync/push'),
        headers: _json,
        body: jsonEncode({
          'yoklamalar': [
            for (final y in kayitlar)
              {'id': y.id, 'dersId': y.dersId, 'ogrenciNo': y.ogrenciNo, 'zaman': y.zaman.toIso8601String()},
          ],
        }))) as Map;
    final kabul = ((b['kabul'] as List?) ?? []).map((e) => e.toString()).toList();
    final red = {
      for (final r in ((b['red'] as List?) ?? []).cast<Map>()) r['id'].toString(): (r['message'] ?? 'Reddedildi').toString(),
    };
    return (kabul, red);
  }

  // ---------- Bağlantı testi ----------
  /// Spring Actuator `/actuator/health`. Gecikmeyi ms olarak döndürür.
  Future<int> ping() async {
    final sw = Stopwatch()..start();
    try {
      final r = await http.get(Uri.parse('$baseUrl/actuator/health')).timeout(_timeout);
      if (r.statusCode >= 400) {
        await dersler(); // actuator kapalıysa yedek test
      }
    } on TimeoutException {
      throw ApiException('Sunucu yanıt vermedi');
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException('Sunucuya bağlanılamadı');
    }
    return sw.elapsedMilliseconds;
  }
}
