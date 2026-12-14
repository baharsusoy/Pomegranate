import 'package:flutter/material.dart';

import '../kuyruk.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';
import 'ogrenci_detay_screen.dart';
import 'ogrenci_kayit_screen.dart';

enum _Filtre { tumu, yuzlu, eksik }

/// 4 · Öğrenciler — telefondaki veritabanından; arama ve filtre telefonda yapılır.
class OgrencilerScreen extends StatefulWidget {
  const OgrencilerScreen({super.key});

  @override
  State<OgrencilerScreen> createState() => _OgrencilerScreenState();
}

class _OgrencilerScreenState extends State<OgrencilerScreen> {
  final _kuyruk = YoklamaKuyrugu.instance;
  List<Ogrenci>? _liste;
  String _ara = '';
  _Filtre _filtre = _Filtre.tumu;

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
    final l = await _kuyruk.ogrenciler();
    if (mounted) setState(() => _liste = l);
  }

  Future<void> _ac(Widget sayfa) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => sayfa));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final tum = _liste ?? [];
    final yuzsuz = tum.where((o) => !o.yuzKayitli).length;
    final q = _ara.toLowerCase();
    final liste = tum.where((o) {
      if (_filtre == _Filtre.yuzlu && !o.yuzKayitli) return false;
      if (_filtre == _Filtre.eksik && o.yuzKayitli) return false;
      return q.isEmpty || o.adSoyad.toLowerCase().contains(q) || o.ogrenciNo.contains(q);
    }).toList();

    return Column(children: [
      NarHeader(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 18),
        gap: 14,
        children: [
          HeaderTitle(
            ust: _liste == null ? 'Yükleniyor…' : '${tum.length} kayıtlı · $yuzsuz yüzsüz',
            baslik: 'Öğrenciler',
            trailing: KareButon(icon: Icons.add, etiket: 'Öğrenci ekle', onTap: () => _ac(const OgrenciKayitScreen())),
          ),
          HeaderArama(ipucu: 'Ad veya öğrenci no', onChanged: (v) => setState(() => _ara = v)),
          Row(children: [
            for (final f in _Filtre.values) ...[
              _Cip(
                metin: switch (f) { _Filtre.tumu => 'Tümü', _Filtre.yuzlu => 'Yüz kayıtlı', _Filtre.eksik => 'Yüz eksik' },
                secili: _filtre == f,
                onTap: () => setState(() => _filtre = f),
              ),
              const SizedBox(width: 8),
            ],
          ]),
        ],
      ),
      Expanded(
        child: tum.isEmpty && _liste != null && _kuyruk.hicSenkronizeEdilmedi
            ? BosDurum(
                metin: 'Telefonda henüz öğrenci yok. Sunucu açıkken bir kez senkronize et.',
                onTekrar: _kuyruk.senkronizeEdiliyor ? null : () => senkronizeEt(context),
                tekrarEtiket: 'Senkronize et',
              )
            : _liste == null
                ? Center(child: CircularProgressIndicator(color: c.accent))
                : liste.isEmpty
                    ? const BosDurum(metin: 'Gösterilecek öğrenci yok.')
                    : RefreshIndicator(
                        color: c.accent,
                        onRefresh: () => senkronizeEt(context),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
                          itemCount: liste.length,
                          separatorBuilder: (_, __) => Divider(height: 1, color: c.line),
                          itemBuilder: (_, i) {
                            final o = liste[i];
                            return InkWell(
                              onTap: () => _ac(OgrenciDetayScreen(ogrenciNo: o.ogrenciNo)),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                child: Row(children: [
                                  Avatar(o.bas),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(o.adSoyad, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text)),
                                      const SizedBox(height: 2),
                                      Text(o.ogrenciNo, style: NarText.mono(12, color: c.muted)),
                                    ]),
                                  ),
                                  o.yuzKayitli
                                      ? Rozet('Yüz', renk: c.ok, zemin: c.okBg, icon: Icons.check)
                                      : Rozet('Yüz eksik', renk: c.err, zemin: c.errBg),
                                ]),
                              ),
                            );
                          },
                        ),
                      ),
      ),
    ]);
  }
}

class _Cip extends StatelessWidget {
  const _Cip({required this.metin, required this.secili, required this.onTap});

  final String metin;
  final bool secili;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Semantics(
      button: true,
      selected: secili,
      child: Material(
        color: secili ? c.headerText : Colors.transparent,
        shape: StadiumBorder(side: secili ? BorderSide.none : BorderSide(color: c.headerLine)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            child: Text(
              metin,
              style: TextStyle(
                fontSize: 13,
                fontWeight: secili ? FontWeight.w600 : FontWeight.w500,
                color: secili ? c.headerBg : c.headerText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
