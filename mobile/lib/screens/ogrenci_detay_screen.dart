import 'package:flutter/material.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';
import 'ogrenci_kayit_screen.dart';

/// 6 · Öğrenci detayı — GET /students/{no}, GET /attendance/student/{no},
/// PUT /students/{no} (ad düzenle), DELETE /students/{ogrenciId}.
class OgrenciDetayScreen extends StatefulWidget {
  const OgrenciDetayScreen({super.key, required this.ogrenciNo});

  final String ogrenciNo;

  @override
  State<OgrenciDetayScreen> createState() => _OgrenciDetayScreenState();
}

class _OgrenciDetayScreenState extends State<OgrenciDetayScreen> {
  Ogrenci? _o;
  List<YoklamaKaydi>? _gecmis;
  Object? _hata;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _yukle());
  }

  Future<void> _yukle() async {
    final api = apiOf(context);
    try {
      final o = await api.ogrenci(widget.ogrenciNo);
      final g = await api.ogrenciGecmisi(widget.ogrenciNo);
      g.sort((a, b) => b.tarih.compareTo(a.tarih));
      if (mounted) {
        setState(() {
          _o = o;
          _gecmis = g;
          _hata = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _hata = e);
    }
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
      await apiOf(context).ogrenciGuncelle(o.ogrenciNo, adSoyad: yeni);
      _yukle();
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
      // Önce yoklamalar, sonra öğrenci (backend foreign key hatası vermesin diye).
      final silinen = await apiOf(context).ogrenciSilTumuyle(o);
      if (!mounted) return;
      bilgiGoster(context, '${o.adSoyad} silindi${silinen > 0 ? ' ($silinen yoklama kaydıyla birlikte)' : ''}');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) hataGoster(context, 'Silinemedi: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final o = _o;

    if (_hata != null || o == null) {
      return Scaffold(
        body: Column(children: [
          NarHeader(padding: const EdgeInsets.fromLTRB(12, 16, 12, 16), children: const [GeriSatiri()]),
          Expanded(
            child: _hata != null
                ? BosDurum(metin: _hata.toString(), hata: true, onTekrar: _yukle)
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
                    _yukle();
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
                        Rozet('Var', renk: c.ok, zemin: c.okBg),
                      ]),
                    );
                  },
                ),
        ),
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
