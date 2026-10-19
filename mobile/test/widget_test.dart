import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/models/models.dart';

void main() {
  test('baş harfler Türkçe büyük harfle', () {
    expect(basHarfler('Yazılım Mühendisliği'), 'YM');
    expect(basHarfler('ilker ışık'), 'İI');
  });

  test('yüz vektörü JSON gidiş-dönüş', () {
    final v = YuzVektoru([
      [0.1, 0.2],
      [0.3, 0.4],
    ]);
    expect(YuzVektoru.tryParse(v.toJsonString())!.vektorler.length, 2);
    expect(YuzVektoru.tryParse('eski-base64-verisi'), isNull);
  });
}
