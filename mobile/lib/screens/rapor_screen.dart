import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';

/// Ders · devam raporu. Backend'e dokunmadan, mevcut endpoint'lerden hesaplanır:
///  * GET /attendance/course/{id}/all → yoklama yapılan günler ve kimin geldiği
///  * GET /students → "tüm öğrenciler" görünümünde hiç gelmeyenleri de eklemek için
/// "Yapılan ders" = yoklamada en az bir kayıt olan farklı gün sayısı.
class RaporScreen extends StatefulWidget {
  const RaporScreen({super.key, required this.ders});

  final Ders ders;

  @override
  State<RaporScreen> createState() => _RaporScreenState();
}

class _Satir {
  _Satir(this.no, this.ad);
  final String no, ad;
  final Set<DateTime> gunler = {};
  int get sayi => gunler.length;
}

class _RaporScreenState extends State<RaporScreen> {
  List<YoklamaKaydi>? _kayitlar;
  List<Ogrenci> _ogrenciler = [];
  Object? _hata;
  bool _tumOgrenciler = false;
  bool _paylasiliyor = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _yukle());
  }

  Future<void> _yukle() async {
    final api = apiOf(context);
    try {
      final k = await api.dersGecmisi(widget.ders.dersId);
      List<Ogrenci> o = [];
      try {
        o = await api.ogrenciler();
      } catch (_) {}
      if (mounted) {
        setState(() {
          _kayitlar = k;
          _ogrenciler = o;
          _hata = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _hata = e);
    }
  }

  static DateTime _gun(DateTime d) => DateTime(d.year, d.month, d.day);

  List<DateTime> get _gunler {
    final s = {for (final k in _kayitlar ?? <YoklamaKaydi>[]) _gun(k.tarih)}.toList()..sort();
    return s;
  }

  List<_Satir> get _satirlar {
    final m = <String, _Satir>{};
    if (_tumOgrenciler) {
      for (final o in _ogrenciler) {
        m[o.ogrenciNo] = _Satir(o.ogrenciNo, o.adSoyad);
      }
    }
    for (final k in _kayitlar ?? <YoklamaKaydi>[]) {
      m.putIfAbsent(k.ogrenciNo, () => _Satir(k.ogrenciNo, k.adSoyad)).gunler.add(_gun(k.tarih));
    }
    // En düşük devam en üstte: hocanın asıl bakacağı yer.
    return m.values.toList()
      ..sort((a, b) {
        final c = a.sayi.compareTo(b.sayi);
        return c != 0 ? c : a.ad.compareTo(b.ad);
      });
  }

  String _tarihNokta(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

  /// Excel'in Türkçe ayarlarıyla düzgün açılsın diye: UTF-8 BOM + ';' ayırıcı.
  String _csv() {
    final gunler = _gunler;
    final toplam = gunler.length;
    String h(String s) => s.contains(';') || s.contains('"') ? '"${s.replaceAll('"', '""')}"' : s;
    final b = StringBuffer('﻿');
    b.writeln(['Öğrenci No', 'Ad Soyad', 'Katıldığı', 'Toplam Ders', 'Devam %', ...gunler.map(_tarihNokta)].map(h).join(';'));
    for (final s in _satirlar) {
      final yuzde = toplam == 0 ? 0 : (s.sayi * 100 / toplam).round();
      b.writeln([
        s.no,
        s.ad,
        '${s.sayi}',
        '$toplam',
        '$yuzde',
        ...gunler.map((g) => s.gunler.contains(g) ? 'VAR' : ''),
      ].map(h).join(';'));
    }
    return b.toString();
  }

  Future<void> _paylas() async {
    setState(() => _paylasiliyor = true);
    try {
      final dir = await getTemporaryDirectory();
      final kod = widget.ders.dersKodu.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '');
      final f = File('${dir.path}/yoklama_${kod}_${isoTarih(DateTime.now())}.csv');
      await f.writeAsString(_csv(), encoding: utf8);
      await SharePlus.instance.share(ShareParams(
        files: [XFile(f.path, mimeType: 'text/csv')],
        subject: '${widget.ders.dersKodu} · ${widget.ders.dersAdi} yoklama raporu',
        text: '${widget.ders.dersKodu} yoklama raporu (Pomegranate)',
      ));
    } catch (e) {
      if (mounted) hataGoster(context, 'Paylaşılamadı: $e');
    } finally {
      if (mounted) setState(() => _paylasiliyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final yuklendi = _kayitlar != null;
    final gunler = _gunler;
    final toplam = gunler.length;
    final satirlar = _satirlar;
    final ortalama = toplam == 0 ? 0 : ((_kayitlar?.length ?? 0) / toplam).round();
    final gunSayi = <DateTime, int>{};
    for (final k in _kayitlar ?? <YoklamaKaydi>[]) {
      gunSayi.update(_gun(k.tarih), (v) => v + 1, ifAbsent: () => 1);
    }
    final enCokGun = gunSayi.values.fold<int>(0, (a, b) => b > a ? b : a);
    final ortYuzde = satirlar.isEmpty || toplam == 0
        ? 0
        : (satirlar.map((s) => s.sayi / toplam).reduce((a, b) => a + b) * 100 / satirlar.length).round();

    return Scaffold(
      body: Column(children: [
        NarHeader(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
          gap: 6,
          children: [
            GeriSatiri(
              sag: IconButton(
                tooltip: 'CSV olarak paylaş',
                onPressed: yuklendi && toplam > 0 && !_paylasiliyor ? _paylas : null,
                icon: Icon(Icons.ios_share, color: c.headerMuted),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${widget.ders.dersKodu} · DEVAM RAPORU', style: NarText.mono(13, color: c.headerAccent)),
                const SizedBox(height: 6),
                Text(widget.ders.dersAdi, style: NarText.display(28, color: c.headerText)),
              ]),
            ),
            if (yuklendi)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                child: Row(children: [
                  _Kutu(sayi: '$toplam', etiket: 'yapılan ders'),
                  const SizedBox(width: 8),
                  _Kutu(sayi: '$ortalama', etiket: 'ort. katılım'),
                  const SizedBox(width: 8),
                  _Kutu(sayi: '%$ortYuzde', etiket: 'ort. devam'),
                ]),
              ),
          ],
        ),
        Expanded(
          child: _hata != null
              ? BosDurum(metin: _hata.toString(), hata: true, onTekrar: _yukle)
              : !yuklendi
                  ? Center(child: CircularProgressIndicator(color: c.accent))
                  : toplam == 0
                      ? const BosDurum(metin: 'Bu derste henüz yoklama yapılmadı.')
                      : ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
                          Parcali<bool>(
                            secenekler: const {false: 'Gelenler', true: 'Tüm öğrenciler'},
                            secili: _tumOgrenciler,
                            onSec: (v) => setState(() => _tumOgrenciler = v),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _tumOgrenciler
                                ? 'Sistemdeki bütün öğrenciler; bu derse hiç gelmeyenler %0 görünür.'
                                : 'Bu derse en az bir kez gelmiş öğrenciler. En düşük devam en üstte.',
                            style: TextStyle(fontSize: 12, color: c.muted),
                          ),
                          const SizedBox(height: 8),
                          for (final s in satirlar) _OgrenciSatiri(satir: s, toplam: toplam),
                          const SizedBox(height: 20),
                          const BolumBasligi('Ders günleri'),
                          const SizedBox(height: 8),
                          for (final g in gunler.reversed)
                            _GunSatiri(
                              tarih: '${tarihOrta(g)} ${g.year}',
                              sayi: gunSayi[g] ?? 0,
                              enCok: enCokGun,
                            ),
                          const SizedBox(height: 16),
                          SizedBox(
                            height: 52,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: c.page == NarColors.bordo ? NarColors.parlakNar : NarColors.bordo,
                                foregroundColor: NarColors.acikPembe,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: _paylasiliyor ? null : _paylas,
                              icon: const Icon(Icons.table_chart_outlined),
                              label: Text(_paylasiliyor ? 'Hazırlanıyor…' : 'Excel / CSV olarak paylaş',
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                            ),
                          ),
                        ]),
        ),
      ]),
    );
  }
}

class _Kutu extends StatelessWidget {
  const _Kutu({required this.sayi, required this.etiket});
  final String sayi, etiket;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: c.headerRaised, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(sayi, style: NarText.display(22, color: c.headerText)),
          const SizedBox(height: 2),
          Text(etiket, style: TextStyle(fontSize: 12, color: c.headerMuted)),
        ]),
      ),
    );
  }
}

class _OgrenciSatiri extends StatelessWidget {
  const _OgrenciSatiri({required this.satir, required this.toplam});
  final _Satir satir;
  final int toplam;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final oran = toplam == 0 ? 0.0 : satir.sayi / toplam;
    final yuzde = (oran * 100).round();
    final renk = oran >= 0.7
        ? durumRengi(context, 'ok')
        : oran >= 0.5
            ? durumRengi(context, 'warn')
            : durumRengi(context, 'err');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
      child: Row(children: [
        Avatar(basHarfler(satir.ad)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(satir.ad, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text)),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: oran, minHeight: 6, backgroundColor: c.chip, color: renk.halka),
            ),
            const SizedBox(height: 4),
            Text('${satir.no} · ${satir.sayi}/$toplam ders', style: NarText.mono(12, color: c.muted)),
          ]),
        ),
        const SizedBox(width: 12),
        Rozet('%$yuzde', renk: renk.renk, zemin: renk.zemin),
      ]),
    );
  }
}

class _GunSatiri extends StatelessWidget {
  const _GunSatiri({required this.tarih, required this.sayi, required this.enCok});
  final String tarih;
  final int sayi, enCok;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        SizedBox(width: 110, child: Text(tarih, style: TextStyle(fontSize: 14, color: c.text))),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: enCok == 0 ? 0 : (sayi / enCok).clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: c.chip,
              color: c.accent,
            ),
          ),
        ),
        SizedBox(
          width: 44,
          child: Text('$sayi', textAlign: TextAlign.right, style: NarText.display(16, color: c.text)),
        ),
      ]),
    );
  }
}
