import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Görüntü koordinatındaki bir kutuyu, `BoxFit.cover` ile gösterilen önizlemenin
/// ekran koordinatına çevirir.
///
/// * [goruntu]: dik görüntünün boyutu (ML Kit kutuları bu koordinatlarda).
/// * [alan]: önizlemenin ekranda kapladığı alan.
/// * [aynali]: ön kamera — önizleme aynalı gösterildiği için x ekseni ters çevrilir.
Rect ekranaCevir(Rect kutu, Size goruntu, Size alan, {bool aynali = false}) {
  // cover: alanı dolduracak kadar büyüt, taşan kısmı ortadan kırp.
  final s = math.max(alan.width / goruntu.width, alan.height / goruntu.height);
  final ox = (alan.width - goruntu.width * s) / 2;
  final oy = (alan.height - goruntu.height * s) / 2;

  var sol = kutu.left * s + ox;
  var sag = kutu.right * s + ox;
  if (aynali) {
    final yeniSol = alan.width - sag;
    sag = alan.width - sol;
    sol = yeniSol;
  }
  return Rect.fromLTRB(sol, kutu.top * s + oy, sag, kutu.bottom * s + oy);
}

/// Ekrana çizilecek tek bir kutu.
class KutuGorunum {
  const KutuGorunum({required this.kutu, required this.renk, this.etiket, this.yaziRengi = const Color(0xFF140408), this.kalin = true});

  /// Dik görüntü koordinatında kutu.
  final Rect kutu;
  final Color renk;
  final String? etiket;
  final Color yaziRengi;
  final bool kalin;
}

/// Karedeki her yüzün etrafına durum renginde kutu, üstüne isim etiketi çizer.
class YuzKutulariPainter extends CustomPainter {
  YuzKutulariPainter({required this.kutular, required this.goruntuBoyutu, required this.aynali});

  final List<KutuGorunum> kutular;
  final Size goruntuBoyutu;
  final bool aynali;

  @override
  void paint(Canvas canvas, Size size) {
    for (final k in kutular) {
      final r = ekranaCevir(k.kutu, goruntuBoyutu, size, aynali: aynali);
      final cizgi = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = k.kalin ? 3 : 2
        ..color = k.renk;
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(10)), cizgi);

      final etiket = k.etiket;
      if (etiket == null) continue;
      final tp = TextPainter(
        text: TextSpan(text: etiket, style: TextStyle(color: k.yaziRengi, fontSize: 13, fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: math.max(60.0, size.width - 16));
      final zw = tp.width + 14, zh = tp.height + 6;
      // Etiket kutunun üstünde; ekranın tepesine taşarsa kutunun içine, yanlara taşarsa içeri kaydır.
      var ust = r.top - zh - 4;
      if (ust < 0) ust = r.top + 4;
      final sol = r.left.clamp(4.0, math.max(4.0, size.width - zw - 4)).toDouble();
      final zemin = Rect.fromLTWH(sol, ust, zw, zh);
      canvas.drawRRect(RRect.fromRectAndRadius(zemin, const Radius.circular(7)), Paint()..color = k.renk);
      tp.paint(canvas, Offset(sol + 7, ust + 3));
    }
  }

  @override
  bool shouldRepaint(YuzKutulariPainter eski) =>
      eski.kutular != kutular || eski.goruntuBoyutu != goruntuBoyutu || eski.aynali != aynali;
}
