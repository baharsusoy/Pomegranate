import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/api/api_client.dart';
import 'package:pomegranate_mobile/models/models.dart';

/// Ders/öğrenci silmeyi denemek için sahte API. [yeni]: oturum destekli backend (bağlı kayıtları
/// kendisi siler); false: eski backend (yoklaması olan ders/öğrenci foreign key yüzünden silinmez).
class SahteSilmeApi extends ApiClient {
  SahteSilmeApi({required this.yeni, this.yoklamaSayisi = 2}) : super('http://silme');
  final bool yeni;
  int yoklamaSayisi;
  final cagrilar = <String>[];

  YoklamaKaydi _k(int id) => YoklamaKaydi(
      yoklamaId: id,
      ogrenciId: 7,
      ogrenciNo: '2201',
      adSoyad: 'Ali',
      dersId: 1,
      dersKodu: 'X',
      dersAdi: 'X',
      tarih: DateTime(2026, 12, 1));

  @override
  Future<dynamic> dersSil(int dersId) async {
    cagrilar.add('ders sil');
    if (!yeni && yoklamaSayisi > 0) throw ApiException('foreign key', durumKodu: 500);
    if (yeni) {
      final n = yoklamaSayisi;
      yoklamaSayisi = 0;
      return {'status': 'success', 'silinenYoklamaSayisi': n};
    }
    return {'status': 'success'};
  }

  @override
  Future<List<YoklamaKaydi>> dersGecmisi(int dersId) async => [for (var i = 0; i < yoklamaSayisi; i++) _k(i + 1)];

  @override
  Future<List<YoklamaKaydi>> ogrenciGecmisi(String no) async => [for (var i = 0; i < yoklamaSayisi; i++) _k(i + 1)];

  @override
  Future<void> yoklamaSil(int yoklamaId) async {
    cagrilar.add('yoklama sil');
    yoklamaSayisi--;
  }

  @override
  Future<void> ogrenciSilNo(String ogrenciNo) async {
    cagrilar.add('ogrenci sil no');
    if (!yeni) throw ApiException('Hata 404', durumKodu: 404);
  }

  @override
  Future<void> ogrenciSil(int ogrenciId) async {
    cagrilar.add('ogrenci sil id');
    if (yoklamaSayisi > 0) throw ApiException('foreign key', durumKodu: 500);
  }
}

void main() {
  final ali = Ogrenci(ogrenciId: 7, ogrenciNo: '2201', adSoyad: 'Ali');

  test('yeni backend: ders tek istekte silinir, sayıyı sunucu söyler', () async {
    final api = SahteSilmeApi(yeni: true);
    expect(await api.dersSilTumuyle(1), 2);
    expect(api.cagrilar, ['ders sil']);
  });

  test('eski backend: foreign key reddi → önce yoklamalar tek tek, sonra ders', () async {
    final api = SahteSilmeApi(yeni: false);
    expect(await api.dersSilTumuyle(1), 2);
    expect(api.cagrilar, ['ders sil', 'yoklama sil', 'yoklama sil', 'ders sil']);
  });

  test('bağlantı yoksa eski yönteme geçilmez, hata döner', () async {
    final api = _BaglantisizApi();
    expect(() => api.dersSilTumuyle(1), throwsA(isA<ApiException>()));
  });

  test('yeni backend: öğrenci numarayla tek istekte silinir', () async {
    final api = SahteSilmeApi(yeni: true);
    expect(await api.ogrenciSilTumuyle(ali), isNull); // sayı bilinmiyor: ekran kendi sayısını gösterir
    expect(api.cagrilar, ['ogrenci sil no']);
  });

  test('eski backend: numarayla silme ucu yok → eski yöntem (yoklamalar, sonra id ile)', () async {
    final api = SahteSilmeApi(yeni: false);
    expect(await api.ogrenciSilTumuyle(ali), 2);
    expect(api.cagrilar, ['ogrenci sil no', 'yoklama sil', 'yoklama sil', 'ogrenci sil id']);
  });
}

class _BaglantisizApi extends SahteSilmeApi {
  _BaglantisizApi() : super(yeni: true);
  @override
  Future<dynamic> dersSil(int dersId) async => throw ApiException('yok', baglanti: true);
}
