import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../db/yerel_db.dart' show KayitliOgrenci;
import '../models/models.dart';

class ApiException implements Exception {
  ApiException(this.message, {this.baglanti = false, this.durumKodu});
  final String message;

  /// true: sunucuya hiç ulaşılamadı (ağ/zaman aşımı). false: sunucu bir hata döndürdü.
  final bool baglanti;

  /// Sunucunun döndürdüğü HTTP kodu (varsa).
  final int? durumKodu;

  /// 401: token yok, süresi dolmuş, geçersiz ya da hesap pasif (girişte: kullanıcı adı/şifre hatalı).
  bool get yetkisiz => durumKodu == 401;

  /// 403: token geçerli ama bu ders/oturum/yoklama başka hocanın ya da işlem ADMIN istiyor.
  bool get yasak => durumKodu == 403;

  bool get bulunamadi => durumKodu == 404;
  bool get cakisma => durumKodu == 409;

  /// Sunucu tarafı geçici hata (5xx): tekrar denenebilir.
  bool get sunucuHatasi => (durumKodu ?? 0) >= 500;

  @override
  String toString() => message;
}

/// Spring Boot backend (/api) istemcisi. Giriş, kayıt ve boşta ders listesi dışındaki bütün
/// isteklere `Authorization: Bearer <token>` eklenir.
class ApiClient {
  ApiClient(this.baseUrl, {this.token, this.yetkisizken});

  /// Örn. http://192.168.1.24:8080
  final String baseUrl;

  /// JWT (giriş yapılmadıysa null).
  final String? token;

  /// Korumalı bir istek 401 alınca çağrılır (token süresi dolmuş / hesap pasif).
  final void Function()? yetkisizken;

  static const _timeout = Duration(seconds: 10);

  Map<String, String> _h({bool govde = false}) => {
        'Accept': 'application/json',
        if (govde) 'Content-Type': 'application/json; charset=utf-8',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Uri _u(String path, [Map<String, String>? q]) => Uri.parse('$baseUrl/api$path').replace(queryParameters: q);

  Future<dynamic> _get(String path, [Map<String, String>? q]) => _send(() => http.get(_u(path, q), headers: _h()));
  Future<dynamic> _post(String path, [Object? body, bool korumali = true]) => _send(
      () => http.post(_u(path), headers: _h(govde: body != null), body: body == null ? null : jsonEncode(body)),
      korumali: korumali);
  Future<dynamic> _put(String path, Object body) =>
      _send(() => http.put(_u(path), headers: _h(govde: true), body: jsonEncode(body)));
  Future<dynamic> _delete(String path) => _send(() => http.delete(_u(path), headers: _h()));

  Future<dynamic> _send(Future<http.Response> Function() f, {bool korumali = true}) async {
    final http.Response r;
    try {
      r = await f().timeout(_timeout);
    } on TimeoutException {
      throw ApiException('Sunucu yanıt vermedi ($baseUrl)', baglanti: true);
    } catch (e) {
      throw ApiException('Sunucuya bağlanılamadı ($baseUrl)', baglanti: true);
    }
    dynamic body;
    try {
      body = r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      body = null;
    }
    if (r.statusCode >= 400) {
      final msg = body is Map && body['message'] != null ? body['message'].toString() : 'Hata ${r.statusCode}';
      if (r.statusCode == 401 && korumali) yetkisizken?.call();
      throw ApiException(msg, durumKodu: r.statusCode);
    }
    if (body is Map && body['status'] == 'error') {
      throw ApiException((body['message'] ?? 'Bilinmeyen hata').toString(), durumKodu: r.statusCode);
    }
    return body;
  }

  // ---------- Kimlik doğrulama ve profil ----------

  /// GET /auth/available-courses (token gerekmez): henüz sahibi olmayan dersler.
  Future<List<Ders>> bostaDersler() async {
    final b = await _get('/auth/available-courses');
    return (b as List).map((e) => Ders.fromJson((e as Map).cast<String, dynamic>())).toList();
  }

  /// POST /auth/login → {token, gecerlilikSuresiDakika, hoca}.
  Future<GirisSonucu> girisYap(String kullaniciAdi, String sifre) async {
    final b = await _post('/auth/login', {'kullaniciAdi': kullaniciAdi, 'sifre': sifre}, false);
    return GirisSonucu.fromJson((b as Map).cast<String, dynamic>());
  }

  /// POST /auth/register. Seçilen derslerden biri o sırada alınmışsa 409 (hiçbir şey oluşmaz).
  Future<GirisSonucu> kayitOl({
    required String adSoyad,
    required String kullaniciAdi,
    required String sifre,
    String? email,
    List<int> dersIdListesi = const [],
  }) async {
    final b = await _post(
        '/auth/register',
        {
          'adSoyad': adSoyad,
          'kullaniciAdi': kullaniciAdi,
          'sifre': sifre,
          if (email != null && email.isNotEmpty) 'email': email,
          'dersIdListesi': dersIdListesi,
        },
        false);
    return GirisSonucu.fromJson((b as Map).cast<String, dynamic>());
  }

  /// GET /auth/me
  Future<Hoca> ben() async => Hoca.fromJson(((await _get('/auth/me')) as Map).cast<String, dynamic>());

  /// PUT /profile
  Future<Hoca> profilGuncelle({required String adSoyad, String? email}) async {
    final b = await _put('/profile', {'adSoyad': adSoyad, 'email': email ?? ''}) as Map;
    return Hoca.fromJson((b['data'] as Map).cast<String, dynamic>());
  }

  /// PUT /profile/password (mevcut şifre yanlışsa 400).
  Future<void> sifreDegistir(String mevcut, String yeni) =>
      _put('/profile/password', {'mevcutSifre': mevcut, 'yeniSifre': yeni});

  // ---------- Dersler ----------

  /// HOCA: yalnızca kendi dersleri. ADMIN: hepsi.
  Future<List<Ders>> dersler() async {
    final b = await _get('/courses');
    return (b as List).map((e) => Ders.fromJson((e as Map).cast<String, dynamic>())).toList();
  }

  /// Yeni ders otomatik olarak token sahibine bağlanır. Kod varsa 409.
  Future<Ders> dersEkle(String kod, String ad) async {
    final b = await _post('/courses', {'dersKodu': kod, 'dersAdi': ad}) as Map;
    return Ders.fromJson((b['data'] as Map).cast<String, dynamic>());
  }

  /// POST /courses/{id}/claim: boşta dersi üzerine alır (alınmışsa 409).
  Future<Ders> dersSahiplen(int dersId) async {
    final b = await _post('/courses/$dersId/claim') as Map;
    return Ders.fromJson((b['data'] as Map).cast<String, dynamic>());
  }

  /// Dersi bağlı oturum ve yoklamalarıyla siler. Silinen yoklama sayısını döner.
  Future<int> dersSil(int dersId) async {
    final b = await _delete('/courses/$dersId');
    return b is Map && b['silinenYoklamaSayisi'] is num ? (b['silinenYoklamaSayisi'] as num).toInt() : 0;
  }

  // ---------- Öğrenciler (ortak havuz) ----------

  Future<List<Ogrenci>> ogrenciler() async {
    final b = await _get('/students');
    return (b as List).map((e) => Ogrenci.fromJson((e as Map).cast<String, dynamic>())).toList();
  }

  Future<Ogrenci> ogrenci(String no) async =>
      Ogrenci.fromJson(((await _get('/students/${Uri.encodeComponent(no)}')) as Map).cast<String, dynamic>());

  /// POST /students/enroll. [yuzVeri]: [YuzVektoru.toJsonString] çıktısı. Numara varsa 409.
  Future<Ogrenci> ogrenciKaydet(String no, String adSoyad, String? yuzVeri) async {
    final b = await _post('/students/enroll', {
      'ogrenciNo': no,
      'adSoyad': adSoyad,
      if (yuzVeri != null) 'yuzFotoBase64': yuzVeri,
    }) as Map;
    return Ogrenci.fromJson((b['data'] as Map).cast<String, dynamic>());
  }

  Future<Ogrenci> ogrenciGuncelle(String no, {String? adSoyad, String? yuzVeri}) async {
    final b = await _put('/students/${Uri.encodeComponent(no)}', {
      if (adSoyad != null) 'adSoyad': adSoyad,
      if (yuzVeri != null) 'yuzFotoBase64': yuzVeri,
    }) as Map;
    return Ogrenci.fromJson((b['data'] as Map).cast<String, dynamic>());
  }

  /// Yalnızca ADMIN (HOCA → 403). Bağlı yoklamaları sunucu kendisi siler.
  Future<void> ogrenciSil(String no) => _delete('/students/by-no/${Uri.encodeComponent(no)}');

  // ---------- Derse kayıtlı öğrenciler ----------

  Future<List<KayitliOgrenci>> dersOgrencileri(int dersId) async {
    final b = await _get('/courses/$dersId/students');
    return (b as List).map((e) => KayitliOgrenci.fromJson((e as Map).cast<String, dynamic>())).toList();
  }

  /// Zaten kayıtlıysa 409.
  Future<void> derseOgrenciEkle(int dersId, String ogrenciNo) =>
      _post('/courses/$dersId/students', {'ogrenciNo': ogrenciNo});

  /// Kayıtlı değilse 404.
  Future<void> derstenOgrenciCikar(int dersId, String ogrenciNo) =>
      _delete('/courses/$dersId/students/${Uri.encodeComponent(ogrenciNo)}');

  // ---------- Yoklama oturumları ----------

  /// Dersin bütün oturumları (yeniden eskiye).
  Future<List<OturumBilgi>> oturumlar(int dersId) async {
    final b = await _get('/courses/$dersId/sessions');
    return (b as List).map((e) => OturumBilgi.fromJson((e as Map).cast<String, dynamic>())).toList();
  }

  /// Dersin açık oturumu (yoksa null).
  Future<OturumBilgi?> aktifOturum(int dersId) async {
    final b = await _get('/courses/$dersId/sessions/active');
    final d = b is Map ? b['data'] : null;
    return d is Map ? OturumBilgi.fromJson(d.cast<String, dynamic>()) : null;
  }

  /// Oturum açar. Derste açık oturum varsa 409.
  Future<OturumBilgi> oturumAc(int dersId, String tarih, {String? baslik, String? aciklama}) async {
    final b = await _post('/courses/$dersId/sessions', {
      'tarih': tarih,
      if (baslik != null) 'baslik': baslik,
      if (aciklama != null) 'aciklama': aciklama,
    }) as Map;
    return OturumBilgi.fromJson((b['data'] as Map).cast<String, dynamic>());
  }

  /// Kapalı oturumu kapatmak hata vermez.
  Future<void> oturumKapat(int oturumId) => _post('/sessions/$oturumId/close');

  /// Derste başka açık oturum varsa 409.
  Future<void> oturumYenidenAc(int oturumId) => _post('/sessions/$oturumId/reopen');

  /// POST /sessions/{oturumId}/bulk_scan → öğrenci no → (durum, mesaj).
  /// Durum: added, already_present, not_enrolled, not_found, session_closed.
  Future<Map<String, (String, String)>> oturumaTopluYoklama(int oturumId, List<(String, DateTime)> kayitlar) async {
    final b = await _post('/sessions/$oturumId/bulk_scan', {
      'kayitlar': [
        for (final (no, zaman) in kayitlar) {'ogrenciNo': no, 'zaman': isoZamanOfsetli(zaman)},
      ],
    }) as Map;
    return {
      for (final r in ((b['sonuclar'] as List?) ?? []).cast<Map>())
        (r['ogrenciNo'] ?? '').toString(): ((r['durum'] ?? '').toString(), (r['mesaj'] ?? '').toString()),
    };
  }

  /// Oturumdaki yoklama satırları.
  Future<List<YoklamaKaydi>> oturumYoklamasi(int oturumId) => _liste('/sessions/$oturumId/attendance');

  // ---------- Yoklama ----------

  Future<List<YoklamaKaydi>> _liste(String path) async {
    final b = await _get(path);
    return (b as List).map((e) => YoklamaKaydi.fromJson((e as Map).cast<String, dynamic>())).toList();
  }

  /// Dersin bütün yoklama satırları (oturum bilgisiyle).
  Future<List<YoklamaKaydi>> dersGecmisi(int dersId) => _liste('/attendance/course/$dersId/all');

  Future<void> yoklamaSil(int yoklamaId) => _delete('/attendance/$yoklamaId');

  // ---------- Bağlantı testi ----------

  /// Spring Actuator `/actuator/health` (token gerekmez). Gecikmeyi ms olarak döndürür.
  Future<int> ping() async {
    final sw = Stopwatch()..start();
    try {
      final r = await http.get(Uri.parse('$baseUrl/actuator/health')).timeout(_timeout);
      if (r.statusCode >= 400) await bostaDersler(); // actuator kapalıysa yedek test
    } on TimeoutException {
      throw ApiException('Sunucu yanıt vermedi', baglanti: true);
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException('Sunucuya bağlanılamadı ($baseUrl)', baglanti: true);
    }
    return sw.elapsedMilliseconds;
  }
}

/// Giriş / kayıt yanıtı.
class GirisSonucu {
  GirisSonucu({required this.token, required this.gecerlilikDakika, required this.hoca});
  final String token;
  final int gecerlilikDakika;
  final Hoca hoca;

  factory GirisSonucu.fromJson(Map<String, dynamic> j) => GirisSonucu(
        token: j['token'] as String,
        gecerlilikDakika: ((j['gecerlilikSuresiDakika'] ?? 720) as num).toInt(),
        hoca: Hoca.fromJson((j['hoca'] as Map).cast<String, dynamic>()),
      );
}
