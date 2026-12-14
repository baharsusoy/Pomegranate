import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../auth/hesap.dart';

import '../kuyruk.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';
import 'ogrenci_kayit_screen.dart';

/// 6 · Öğrenci detayı — telefondaki veritabanından okur.
/// Ad düzenleme internetsiz yapılır (senkronda PUT /students/{no}). Silme bütün dersleri etkilediği
/// için yalnızca ADMIN'e açık ve internet ister (DELETE /students/by-no/{no}); telefonda kaydedilip
/// henüz gönderilmemiş öğrenci internetsiz silinir.
class OgrenciDetayScreen extends StatefulWidget {
  const OgrenciDetayScreen({super.key, required this.ogrenciNo});

  final String ogrenciNo;

  @override
  State<OgrenciDetayScreen> createState() => _OgrenciDetayScreenState();
}

class _OgrenciDetayScreenState extends State<OgrenciDetayScreen> {
  final _kuyruk = YoklamaKuyrugu.instance;
  Ogrenci? _o;
  List<YoklamaKaydi>? _gecmis;
  bool _yuklendi = false;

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

  /// Sadece telefondaki veritabanından okur.
  Future<void> _yukle() async {
    if (!_kuyruk.acik) return;
    final o = await _kuyruk.ogrenci(widget.ogrenciNo);
    final g = await _kuyruk.kayitlar(ogrenciNo: widget.ogrenciNo);
    if (!mounted) return;
    setState(() {
      _o = o;
      _gecmis = g;
      _yuklendi = true;
    });
  }

  Future<void> _duzenle() async {
    final o = _o;
    if (o == null) return;
    final ctrl = TextEditingController(text: o.adSoyad);
    final yeni = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.nar.sheetBg,
        title: Text('Adı düzenle', style: NarText.display(20, color: context.nar.text)),
        content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(labelText: 'Ad soyad')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Kaydet')),
        ],
      ),
    );
    ctrl.dispose();
    if (yeni == null || yeni.isEmpty || yeni == o.adSoyad || !mounted) return;
    try {
      final api = apiOf(context);
      await _kuyruk.ogrenciGuncelle(o.ogrenciNo, adSoyad: yeni);
      unawaited(_kuyruk.gonder(api).then((_) {}, onError: (_) {}));
    } catch (e) {
      if (mounted) hataGoster(context, e);
    }
  }

  Future<void> _sil() async {
    final o = _o;
    if (o == null) return;
    final n = _gecmis?.length ?? 0;
    if (!await onayla(
      context,
      'Öğrenciyi sil',
      '${o.adSoyad}, yüz verisi${n > 0 ? ' ve $n yoklama kaydı' : ''} silinsin mi? Bu işlem geri alınamaz.',
    )) {
      return;
    }
    if (!mounted) return;
    try {
      await _kuyruk.ogrenciSil(apiOf(context), o);
      if (!mounted) return;
      bilgiGoster(context, '${o.adSoyad} silindi${n > 0 ? ' ($n yoklama kaydıyla birlikte)' : ''}');
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      hataGoster(context, e is ApiException && e.yasak ? 'Öğrenci silmeyi yalnızca yönetici yapabilir' : cevrimiciHata(e, 'Öğrenci silmek'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final o = _o;

    if (o == null) {
      return Scaffold(
        body: Column(children: [
          NarHeader(padding: const EdgeInsets.fromLTRB(12, 16, 12, 16), children: const [GeriSatiri()]),
          Expanded(
            child: _yuklendi
                ? const BosDurum(metin: 'Bu öğrenci telefonda yok. Silinmiş olabilir; senkronize etmeyi dene.')
                : Center(child: CircularProgressIndicator(color: c.accent)),
          ),
        ]),
      );
    }

    final g = _gecmis ?? [];
    return Scaffold(
      body: Column(children: [
        NarHeader(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
          gap: 10,
          children: [
            GeriSatiri(
              sag: TextButton(
                onPressed: _duzenle,
                child: Text('Düzenle', style: TextStyle(color: c.headerAccent, fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(children: [
                Avatar(o.bas, boyut: 72, zemin: c.headerRaised, yazi: c.headerAccent),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(o.adSoyad, style: NarText.display(26, color: c.headerText)),
                    const SizedBox(height: 4),
                    Text(o.ogrenciNo, style: NarText.mono(14, color: c.headerMuted)),
                  ]),
                ),
              ]),
            ),
            Container(
              margin: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(color: c.headerRaised, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: o.yuzKayitli ? const Color(0xFF2F8F62) : NarColors.parlakNar,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(o.yuzKayitli ? Icons.check : Icons.priority_high, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(o.yuzKayitli ? 'Yüz kayıtlı' : 'Yüz eksik',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.headerText)),
                    const SizedBox(height: 2),
                    Text(
                      o.yuzKayitli ? 'Yüz vektörü kayıtlı' : 'Kiosk bu öğrenciyi tanıyamaz',
                      style: TextStyle(fontSize: 13, color: c.headerMuted),
                    ),
                  ]),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.brightButton,
                    minimumSize: const Size(0, 40),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => OgrenciKayitScreen(mevcut: o)));
                  },
                  child: Text(o.yuzKayitli ? 'Yeniden tanıt' : 'Yüz tanıt',
                      style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600)),
                ),
              ]),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Expanded(child: Text('Yoklama geçmişi', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text))),
            Text('${g.length}', style: NarText.display(22, color: c.accent)),
            Text(' kayıt', style: TextStyle(fontSize: 14, color: c.muted)),
          ]),
        ),
        Expanded(
          child: g.isEmpty
              ? const BosDurum(metin: 'Henüz yoklama kaydı yok.')
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: g.length,
                  separatorBuilder: (_, __) => Divider(height: 1, color: c.line),
                  itemBuilder: (_, i) {
                    final k = g[i];
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(children: [
                        SizedBox(
                          width: 52,
                          child: Column(children: [
                            Text(k.tarih.day.toString().padLeft(2, '0'), style: NarText.display(20, color: c.text)),
                            Text(ayKisa(k.tarih), style: TextStyle(fontSize: 12, color: c.muted)),
                          ]),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(k.dersAdi, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text)),
                            const SizedBox(height: 2),
                            Text(k.dersKodu, style: NarText.mono(12, color: c.muted)),
                          ]),
                        ),
                        k.bekliyor
                            ? Rozet('Bekliyor', renk: c.muted, zemin: c.chip)
                            : Rozet('Var', renk: c.ok, zemin: c.okBg),
                      ]),
                    );
                  },
                ),
        ),
        // Öğrenci silme ortak havuzu etkiler: yalnızca yönetici (ya da henüz gönderilmemiş öğrenci).
        if (Hesap.instance.hoca?.admin == true || o.yerel)
        Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + MediaQuery.paddingOf(context).bottom),
          child: SizedBox(
            width: double.infinity,
            height: 50,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: c.dangerBorder),
                foregroundColor: c.danger,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _sil,
              child: const Text('Öğrenciyi sil', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ),
          ),
        ),
      ]),
    );
  }
}
