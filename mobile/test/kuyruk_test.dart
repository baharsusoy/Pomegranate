import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/api/api_client.dart';
import 'package:pomegranate_mobile/face/face_service.dart';
import 'package:pomegranate_mobile/kuyruk.dart';
import 'package:pomegranate_mobile/models/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final ders = Ders(dersId: 1, dersKodu: 'BSM301', dersAdi: 'İşletim Sistemleri');
  final ali = Ogrenci(ogrenciId: 7, ogrenciNo: '2201', adSoyad: 'Ali Kaya');

  test('kuyruk: aynı gün aynı öğrenci bir kez eklenir, kalıcıdır', () async {
    SharedPreferences.setMockInitialValues({});
    final k = YoklamaKuyrugu.instance;
    await k.yukle();
    expect(await k.ekle(ders, ali), isTrue);
    expect(await k.ekle(ders, ali), isFalse);
    expect(k.bekleyenSayisi(1), 1);
    await k.yukle(); // diskten tekrar oku
    expect(k.bugunku.single.ogrenciNo, '2201');
  });

  test('kuyruk: günü geçmiş kayıt gönderilmez, ayrı listelenir', () async {
    final dun = BekleyenYoklama(
      dersId: 1, dersKodu: 'BSM301', ogrenciNo: '9', adSoyad: 'X',
      zaman: DateTime.now().subtract(const Duration(days: 1)),
    );
    SharedPreferences.setMockInitialValues({'kuyruk_v1': [jsonEncode(dun.toJson())]});
    final k = YoklamaKuyrugu.instance;
    await k.yukle();
    expect(k.bugunku, isEmpty);
    expect(k.gunuGecmis.length, 1);
    // Bağlantı yokken gönder: hiçbir şey silinmez
    final (g, kalan) = await k.gonder(ApiClient('http://127.0.0.1:1'));
    expect(g, 0);
    expect(kalan, 0);
    expect(k.gunuGecmis.length, 1);
    await k.gunuGecmisleriSil();
    expect(k.hepsi, isEmpty);
  });

  test('aynı yüz kontrolü: kendisi hariç en yakın öğrenci', () {
    final v = FaceService.normalize([1, 0, 0]);
    final a = Ogrenci(ogrenciId: 1, ogrenciNo: 'A', adSoyad: 'A', yuzVeri: YuzVektoru([v]).toJsonString());
    final b = Ogrenci(ogrenciId: 2, ogrenciNo: 'B', adSoyad: 'B', yuzVeri: YuzVektoru([FaceService.normalize([0, 1, 0])]).toJsonString());
    expect(FaceService.enYakin(v, [a, b])!.$1.ogrenciNo, 'A');
    expect(FaceService.enYakin(v, [a, b], haricNo: 'A')!.$1.ogrenciNo, 'B');
  });

  test('öğrenci önbellek gidiş-dönüş', () {
    final o = Ogrenci.fromJson(ali.toJson());
    expect(o.adSoyad, 'Ali Kaya');
    expect(o.ogrenciId, 7);
  });
}
