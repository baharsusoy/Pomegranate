import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pomegranate_mobile/widgets/yuz_kutulari.dart';

void main() {
  // 720×1280 dik görüntü, 400×800 ekran alanında cover ile gösteriliyor:
  // s = max(400/720, 800/1280) = 0.625 → görüntü 450×800, yatayda 25 px taşar (ox = -25).
  const goruntu = Size(720, 1280);
  const alan = Size(400, 800);

  test('cover: ölçek ve ortadan kırpma', () {
    final r = ekranaCevir(const Rect.fromLTRB(100, 200, 300, 400), goruntu, alan);
    expect(r.left, closeTo(100 * 0.625 - 25, 1e-9));
    expect(r.right, closeTo(300 * 0.625 - 25, 1e-9));
    expect(r.top, closeTo(200 * 0.625, 1e-9));
    expect(r.bottom, closeTo(400 * 0.625, 1e-9));
  });

  test('görüntünün ortası ekranın ortasına düşer', () {
    final r = ekranaCevir(const Rect.fromLTRB(360, 640, 360, 640), goruntu, alan);
    expect(r.left, closeTo(200, 1e-9));
    expect(r.top, closeTo(400, 1e-9));
  });

  test('ön kamera: x ekseni aynalanır, genişlik korunur', () {
    const kutu = Rect.fromLTRB(100, 200, 300, 400);
    final normal = ekranaCevir(kutu, goruntu, alan);
    final ayna = ekranaCevir(kutu, goruntu, alan, aynali: true);
    expect(ayna.left, closeTo(alan.width - normal.right, 1e-9));
    expect(ayna.right, closeTo(alan.width - normal.left, 1e-9));
    expect(ayna.top, normal.top);
    expect(ayna.width, closeTo(normal.width, 1e-9));
  });

  test('alan görüntüden daha yatay: dikeyde kırpılır', () {
    // 720×1280 görüntü, 720×1000 alan: s = max(1, 0.78) = 1 → dikeyde 280 px taşar (oy = -140).
    final r = ekranaCevir(const Rect.fromLTRB(0, 140, 10, 150), goruntu, const Size(720, 1000));
    expect(r.top, closeTo(0, 1e-9));
    expect(r.left, closeTo(0, 1e-9));
  });
}
