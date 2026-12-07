import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/face/face_service.dart';
import 'package:pomegranate_mobile/face/gezici_tanima.dart';
import 'package:pomegranate_mobile/face/yuz_girdisi.dart';
import 'package:pomegranate_mobile/models/models.dart';

/// Yerel sunucudaki gerçek öğrenci veritabanı (`http://192.168.1.2:8080/api/students` veya
/// `POMEGRANATE_TEST_API` ortam değişkeni) üzerinden uçtan uca tanıma doğruluk ve hız testi.
/// Sunucu erişilemiyorsa (CI / çevrimdışı ortam) testler kırılmadan atlanır.
Future<List<Ogrenci>?> _gercekOgrencileriCek() async {
  final jsonYol = Platform.environment['POMEGRANATE_TEST_STUDENTS_JSON'];
  if (jsonYol != null && jsonYol.isNotEmpty) {
    final f = File(jsonYol);
    if (await f.exists()) {
      final list = jsonDecode(await f.readAsString()) as List;
      return list.map((e) => Ogrenci.fromJson(e as Map<String, dynamic>)).toList();
    }
  }
  final base = Platform.environment['POMEGRANATE_TEST_API'] ?? 'http://192.168.1.2:8080';
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final req = await client.getUrl(Uri.parse('$base/api/students')).timeout(const Duration(seconds: 8));
    final res = await req.close().timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    final body = await res.transform(utf8.decoder).join();
    final list = jsonDecode(body) as List;
    return list.map((e) => Ogrenci.fromJson(e as Map<String, dynamic>)).toList();
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

double _dPrime(List<double> a, List<double> b) {
  double ort(List<double> x) => x.reduce((u, v) => u + v) / x.length;
  double varyans(List<double> x, double m) => x.fold(0.0, (t, v) => t + (v - m) * (v - m)) / x.length;
  final ma = ort(a), mb = ort(b);
  return (ma - mb) / math.sqrt(0.5 * (varyans(a, ma) + varyans(b, mb)));
}

double _yuzdelik(List<double> sirali, double p) =>
    sirali[((sirali.length - 1) * p).round().clamp(0, sirali.length - 1)];

List<double> _gurultulu(List<double> baz, List<double> kayma, math.Random rnd, double std) {
  final out = List<double>.filled(baz.length, 0);
  for (var i = 0; i < baz.length; i++) {
    final u1 = math.max(1e-12, rnd.nextDouble());
    final u2 = rnd.nextDouble();
    final z = math.sqrt(-2.0 * math.log(u1)) * math.cos(2.0 * math.pi * u2);
    out[i] = baz[i] + kayma[i] + z * std;
  }
  return FaceService.normalize(out);
}

void main() {
  List<Ogrenci>? ogrenciler;

  setUpAll(() async {
    ogrenciler = await _gercekOgrencileriCek();
  });

  test('gerçek DB: aykırı kayıt temizleme ve galeri merkezleme ayrışmayı artırır', () {
    final l = ogrenciler;
    if (l == null || l.isEmpty) {
      markTestSkipped('Yerel test sunucusuna (192.168.1.2:8080) ulaşılamadı');
      return;
    }

    final yuzluler = l.where((o) => o.vektor != null).toList();
    expect(yuzluler.length, greaterThanOrEqualTo(15));

    // Tüm kayıtlı vektörler 192 boyutlu ve birim normda olmalı.
    var toplamHam = 0, toplamTemiz = 0;
    for (final o in yuzluler) {
      final v = o.vektor!.vektorler;
      toplamHam += v.length;
      toplamTemiz += aykiriVektorleriEle(v).length;
      for (final e in v) {
        expect(e.length, 192);
        final norm = math.sqrt(FaceService.kosinus(e, e));
        expect(norm, closeTo(1.0, 1e-3));
      }
    }
    expect(toplamTemiz, lessThanOrEqualTo(toplamHam));

    // Leave-One-Out: ham eşleştirme vs GaleriIndeksi (temizleme + merkezleme).
    final hamKendi = <double>[], hamBaska = <double>[];
    final optKendi = <double>[], optBaska = <double>[];
    var optDogru = 0, toplamSorgu = 0;

    final temizList = [
      for (final o in yuzluler) (o, aykiriVektorleriEle(o.vektor!.vektorler)),
    ];

    for (var i = 0; i < temizList.length; i++) {
      final (o, embs) = temizList[i];
      if (embs.length < 2) continue;
      for (var p = 0; p < embs.length; p++) {
        final probe = embs[p];
        final galeriAday = <AdayVektor>[
          for (var j = 0; j < temizList.length; j++)
            AdayVektor(
              temizList[j].$1,
              [for (var k = 0; k < temizList[j].$2.length; k++) if (!(j == i && k == p)) temizList[j].$2[k]],
            ),
        ];

        final hamOy = oyVer(probe, galeriAday);
        final optIndeks = GaleriIndeksi(galeriAday);
        final optOy = optIndeks.oyVer(probe);

        // Kendi skoru ve en yakın başka öğrenci skoru (her iki stratejide).
        final baskaAday = galeriAday.where((a) => a.ogrenci.ogrenciNo != o.ogrenciNo).toList();
        final hamKendiSkor = oyVer(probe, [galeriAday[i]]).skor;
        final hamBaskaSkor = oyVer(probe, baskaAday).skor;
        hamKendi.add(hamKendiSkor);
        hamBaska.add(hamBaskaSkor);

        final optBaskaIndeks = GaleriIndeksi(baskaAday);
        final optBaskaSkor = optBaskaIndeks.oyVer(probe).skor;
        final optKendiSkor = optOy.ogrenciNo == o.ogrenciNo ? optOy.skor : hamKendiSkor;
        optKendi.add(optKendiSkor);
        optBaska.add(optBaskaSkor);

        toplamSorgu++;
        if (optOy.ogrenciNo == o.ogrenciNo) optDogru++;
        expect(hamOy.ogrenciNo, isNotNull);
      }
    }

    final hamD = _dPrime(hamKendi, hamBaska);
    final optD = _dPrime(optKendi, optBaska);
    hamBaska.sort();
    optBaska.sort();
    final hamP99 = _yuzdelik(hamBaska, 0.99);
    final optP99 = _yuzdelik(optBaska, 0.99);

    expect(optDogru / toplamSorgu, greaterThanOrEqualTo(0.97));
    expect(optD, greaterThan(hamD), reason: 'optD=$optD hamD=$hamD');
    expect(optP99, lessThan(hamP99), reason: 'optP99=$optP99 hamP99=$hamP99');
  });

  test('gerçek DB: çoklu kare canlı yoklama simülasyonunda hızlı ve güvenli onay', () {
    final l = ogrenciler;
    if (l == null || l.isEmpty) {
      markTestSkipped('Yerel test sunucusuna (192.168.1.2:8080) ulaşılamadı');
      return;
    }

    final adaylar = AdayVektor.hazirla(l);
    final indeks = GaleriIndeksi(adaylar);
    final ayar = KararAyari.esiktan(0.70);
    final rnd = math.Random(42);

    var dogruOnay = 0, yanlisKisi = 0, toplamKare = 0;
    for (final a in adaylar) {
      final baz = a.vektorler.first;
      final kayma = List<double>.generate(192, (_) => (rnd.nextDouble() - 0.5) * 0.06);
      final iz = Iz(1, const Rect.fromLTWH(0, 0, 120, 120), 1, 0);
      for (var k = 1; k <= 6; k++) {
        final v = _gurultulu(baz, kayma, rnd, 0.032);
        final oy = indeks.oyVer(iz.havuzVektor(v));
        iz.oyEkle(oy, ayar, k, vektor: v);
        if (iz.kilitli) {
          toplamKare += k;
          if (iz.ogrenciNo == a.ogrenci.ogrenciNo) {
            dogruOnay++;
          } else {
            yanlisKisi++;
          }
          break;
        }
      }
    }

    expect(yanlisKisi, 0);
    expect(dogruOnay / adaylar.length, greaterThanOrEqualTo(0.98));
    expect(toplamKare / dogruOnay, lessThan(2.5), reason: 'Hızlı 2-kare onayı ile ortalama <2.5 kare beklenir');
  });

  test('gerçek DB: 70 öğrencilik galeride kırpma + netlik + eşleştirme kare bütçesi içinde', () {
    final l = ogrenciler;
    if (l == null || l.isEmpty) {
      markTestSkipped('Yerel test sunucusuna (192.168.1.2:8080) ulaşılamadı');
      return;
    }

    final adaylar = AdayVektor.hazirla(l);
    final indeks = GaleriIndeksi(adaylar);
    const w = 1280, h = 720;
    final bytes = Uint8List(w * h + w * (h >> 1))..fillRange(0, w * h, 130)..fillRange(w * h, w * h + w * (h >> 1), 128);
    final kare = KareVeri(bytes: bytes, genislik: w, yukseklik: h, satirAdimi: w, bgra: false, donus: 90);
    const kutu = Rect.fromLTWH(160, 220, 140, 140);
    final ornekVektor = adaylar.first.vektorler.first;

    final sw = Stopwatch()..start();
    const tur = 30;
    for (var i = 0; i < tur; i++) {
      final g = yuzGirdisi(kare, kutu, 112, 112, rollDerece: 18.0)!;
      keskinlik(g, 112, 112);
      indeks.oyVer(ornekVektor);
    }
    sw.stop();
    final msBasina = sw.elapsedMicroseconds / (tur * 1000.0);
    // Kırpma + eğim düzeltme + netlik + 70 öğrenci eşleştirme toplamı makul kare bütçesinde kalmalı.
    expect(msBasina, lessThan(25.0), reason: 'Ortalama $msBasina ms/yüz');
  });
}
