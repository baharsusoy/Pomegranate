import 'dart:async';

import 'package:flutter/material.dart';

import '../kuyruk.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';

/// Ders · kayıtlı öğrenciler. Liste telefondan okunur; ekleme/çıkarma internetsiz yapılır ve
/// senkronda sunucuya gider (POST /courses/{id}/students, DELETE /courses/{id}/students/{no}).
///
/// Derse öğrenci atanınca kiosk yalnızca bu öğrencilerle eşleştirir ve ders detayında
/// "gelmeyenler" görünür. Hiç kimse atanmamışsa kiosk herkesle eşleştirmeye devam eder.
class DersOgrencileriScreen extends StatefulWidget {
  const DersOgrencileriScreen({super.key, required this.ders});

  final Ders ders;

  @override
  State<DersOgrencileriScreen> createState() => _DersOgrencileriScreenState();
}

class _DersOgrencileriScreenState extends State<DersOgrencileriScreen> {
  final _kuyruk = YoklamaKuyrugu.instance;
  List<Ogrenci>? _kayitli;
  List<Ogrenci> _hepsi = [];
  bool _mesgul = false;

  @override
  void initState() {
    super.initState();
    _kuyruk.addListener(_yukle);
    _yukle();
  }

  @override
  void dispose() {
    _kuyruk.removeListener(_yukle);
    super.dispose();
  }

  Future<void> _yukle() async {
    if (!_kuyruk.acik) return;
    final k = await _kuyruk.dersOgrencileri(widget.ders.dersId);
    final h = await _kuyruk.ogrenciler();
    if (!mounted) return;
    setState(() {
      _kayitli = k;
      _hepsi = h;
    });
  }

  Future<void> _ekle() async {
    final kayitliNo = {for (final o in _kayitli ?? <Ogrenci>[]) o.ogrenciNo};
    final adaylar = _hepsi.where((o) => !kayitliNo.contains(o.ogrenciNo)).toList();
    if (adaylar.isEmpty) {
      bilgiGoster(context, 'Eklenecek öğrenci kalmadı.');
      return;
    }
    final secilen = await showModalBottomSheet<List<Ogrenci>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => FractionallySizedBox(heightFactor: 0.85, child: _CokluSecici(ogrenciler: adaylar)),
    );
    if (secilen == null || secilen.isEmpty || !mounted) return;
    setState(() => _mesgul = true);
    final api = apiOf(context);
    var eklenen = 0;
    String? hata;
    for (final o in secilen) {
      try {
        if (await _kuyruk.derseEkle(widget.ders.dersId, o.ogrenciNo)) eklenen++;
      } catch (e) {
        hata = e.toString();
      }
    }
    unawaited(_kuyruk.gonder(api).then((_) {}, onError: (_) {}));
    if (!mounted) return;
    setState(() => _mesgul = false);
    if (hata != null) {
      hataGoster(context, eklenen > 0 ? '$eklenen öğrenci eklendi, bazıları eklenemedi: $hata' : 'Eklenemedi: $hata');
    } else {
      bilgiGoster(context, '$eklenen öğrenci derse eklendi');
    }
  }

  Future<void> _cikar(Ogrenci o) async {
    if (!await onayla(context, 'Dersten çıkar', '${o.adSoyad}, ${widget.ders.dersKodu} dersinden çıkarılsın mı? '
        'Geçmiş yoklamaları silinmez.', evet: 'Çıkar')) {
      return;
    }
    if (!mounted) return;
    try {
      final api = apiOf(context);
      await _kuyruk.derstenCikar(widget.ders.dersId, o.ogrenciNo);
      unawaited(_kuyruk.gonder(api).then((_) {}, onError: (_) {}));
    } catch (e) {
      if (mounted) hataGoster(context, 'Çıkarılamadı: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final l = _kayitli;
    return Scaffold(
      body: Column(children: [
        NarHeader(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
          gap: 6,
          children: [
            GeriSatiri(
              sag: KareButon(icon: Icons.person_add_alt_1, etiket: 'Öğrenci ekle', onTap: _mesgul ? () {} : _ekle),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.ders.dersKodu, style: NarText.mono(13, color: c.headerAccent)),
                const SizedBox(height: 6),
                Text('Kayıtlı öğrenciler', style: NarText.display(30, color: c.headerText)),
                const SizedBox(height: 4),
                Text(
                  l == null ? '' : '${l.length} öğrenci',
                  style: TextStyle(fontSize: 14, color: c.headerMuted),
                ),
              ]),
            ),
          ],
        ),
        if (_mesgul) LinearProgressIndicator(color: c.accent, minHeight: 2),
        Expanded(
          child: l == null
              ? Center(child: CircularProgressIndicator(color: c.accent))
              : l.isEmpty
                  ? BosDurum(
                      metin: 'Bu derse henüz öğrenci atanmadı.\nAtanana kadar kiosk tüm öğrencilerle eşleştirir.',
                      onTekrar: _mesgul ? null : _ekle,
                      tekrarEtiket: 'Öğrenci ekle',
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                      itemCount: l.length,
                      separatorBuilder: (_, __) => Divider(height: 1, color: c.line),
                      itemBuilder: (_, i) {
                        final o = l[i];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Avatar(o.bas),
                          title: Text(o.adSoyad, style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
                          subtitle: Text(
                            o.yuzKayitli ? o.ogrenciNo : '${o.ogrenciNo} · yüz eksik',
                            style: NarText.mono(12, color: o.yuzKayitli ? c.muted : c.err),
                          ),
                          trailing: IconButton(
                            tooltip: 'Dersten çıkar',
                            onPressed: _mesgul ? null : () => _cikar(o),
                            icon: Icon(Icons.person_remove_outlined, color: c.muted),
                          ),
                        );
                      },
                    ),
        ),
      ]),
    );
  }
}

/// Birden fazla öğrenci seçip tek seferde eklemek için.
class _CokluSecici extends StatefulWidget {
  const _CokluSecici({required this.ogrenciler});
  final List<Ogrenci> ogrenciler;

  @override
  State<_CokluSecici> createState() => _CokluSeciciState();
}

class _CokluSeciciState extends State<_CokluSecici> {
  String _ara = '';
  final Set<String> _secili = {};

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final q = _ara.toLowerCase();
    final l = widget.ogrenciler
        .where((o) => q.isEmpty || o.adSoyad.toLowerCase().contains(q) || o.ogrenciNo.contains(q))
        .toList()
      ..sort((a, b) => a.adSoyad.compareTo(b.adSoyad));
    final hepsiSecili = l.isNotEmpty && l.every((o) => _secili.contains(o.ogrenciNo));
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('Derse ekle', style: NarText.display(24, color: c.text))),
          TextButton(
            onPressed: () => setState(() {
              if (hepsiSecili) {
                _secili.removeAll(l.map((o) => o.ogrenciNo));
              } else {
                _secili.addAll(l.map((o) => o.ogrenciNo));
              }
            }),
            child: Text(hepsiSecili ? 'Seçimi kaldır' : 'Tümünü seç', style: TextStyle(color: c.accent, fontWeight: FontWeight.w600)),
          ),
        ]),
        const SizedBox(height: 8),
        TextField(
          onChanged: (v) => setState(() => _ara = v),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Ad veya öğrenci no'),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.separated(
            itemCount: l.length,
            separatorBuilder: (_, __) => Divider(height: 1, color: c.line),
            itemBuilder: (_, i) {
              final o = l[i];
              final secili = _secili.contains(o.ogrenciNo);
              return CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: secili,
                activeColor: c.accent,
                onChanged: (v) => setState(() => v == true ? _secili.add(o.ogrenciNo) : _secili.remove(o.ogrenciNo)),
                title: Text(o.adSoyad, style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
                subtitle: Text(o.ogrenciNo, style: NarText.mono(12, color: c.muted)),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: NarColors.bordo,
            foregroundColor: NarColors.acikPembe,
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: _secili.isEmpty
              ? null
              : () => Navigator.pop(context, widget.ogrenciler.where((o) => _secili.contains(o.ogrenciNo)).toList()),
          child: Text(_secili.isEmpty ? 'Öğrenci seç' : '${_secili.length} öğrenciyi ekle'),
        ),
      ]),
    );
  }
}
