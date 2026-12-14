import 'dart:async';

import 'package:flutter/material.dart';

import '../kuyruk.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';
import 'ders_detay_screen.dart';

/// 1 · Dersler — telefondaki veritabanından okur. Ders internetsiz de eklenebilir; sunucuya senkronda gider.
class DerslerScreen extends StatefulWidget {
  const DerslerScreen({super.key});

  @override
  State<DerslerScreen> createState() => _DerslerScreenState();
}

class _DerslerScreenState extends State<DerslerScreen> {
  final _kuyruk = YoklamaKuyrugu.instance;
  List<Ders>? _dersler;
  final Map<int, int> _bugun = {};
  String _ara = '';

  @override
  void initState() {
    super.initState();
    _kuyruk.addListener(_yukle); // sync ya da yeni yoklama gelince liste yenilenir
    _yukle();
  }

  @override
  void dispose() {
    _kuyruk.removeListener(_yukle);
    super.dispose();
  }

  /// Sadece telefondaki veritabanından okur; sunucuyu beklemez.
  Future<void> _yukle() async {
    if (!_kuyruk.acik) return;
    final d = await _kuyruk.dersler();
    final bugun = await _kuyruk.kayitlar(gun: DateTime.now());
    if (!mounted) return;
    setState(() {
      _dersler = d;
      _bugun
        ..clear()
        ..addAll({for (final x in d) x.dersId: bugun.where((k) => k.dersId == x.dersId).length});
    });
  }

  Future<void> _dersEkle() async {
    final eklendi = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _DersEkleSheet(),
    );
    if (eklendi == true) await _yukle();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final liste = (_dersler ?? [])
        .where((d) => _ara.isEmpty || '${d.dersKodu} ${d.dersAdi}'.toLowerCase().contains(_ara.toLowerCase()))
        .toList();

    return Column(
      children: [
        NarHeader(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 20),
          gap: 18,
          children: [
            HeaderTitle(
              ust: tarihUzun(DateTime.now()),
              baslik: 'Dersler',
              trailing: KareButon(icon: Icons.add, etiket: 'Ders ekle', onTap: _dersEkle),
            ),
            HeaderArama(ipucu: 'Ders kodu veya adı', onChanged: (v) => setState(() => _ara = v)),
          ],
        ),
        Expanded(
          child: _dersler == null
              ? Center(child: CircularProgressIndicator(color: c.accent))
              : liste.isEmpty && _ara.isEmpty && _kuyruk.hicSenkronizeEdilmedi
                  ? BosDurum(
                      metin: _kuyruk.senkronizeEdiliyor
                          ? 'Sunucudan veriler alınıyor…'
                          : 'Telefonda henüz veri yok. Sunucu açıkken bir kez senkronize et; sonra uygulama sunucusuz da çalışır.',
                      onTekrar: _kuyruk.senkronizeEdiliyor ? null : () => senkronizeEt(context),
                      tekrarEtiket: 'Senkronize et',
                    )
                  : liste.isEmpty
                      ? BosDurum(metin: _ara.isEmpty ? 'Henüz ders yok. Sağ üstten ekleyebilirsin.' : 'Eşleşen ders yok.')
                      : RefreshIndicator(
                          color: c.accent,
                          onRefresh: () => senkronizeEt(context),
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                            itemCount: liste.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 12),
                            itemBuilder: (_, i) => _DersKarti(
                              ders: liste[i],
                              bugun: _bugun[liste[i].dersId],
                              onTap: () async {
                                await Navigator.push(context, MaterialPageRoute(builder: (_) => DersDetayScreen(ders: liste[i])));
                              },
                            ),
                          ),
                        ),
        ),
      ],
    );
  }
}

class _DersKarti extends StatelessWidget {
  const _DersKarti({required this.ders, required this.bugun, required this.onTap});

  final Ders ders;
  final int? bugun;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.page == NarColors.bordo ? c.headerLine : const Color(0xFFEADFE0))),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.avatarBg, borderRadius: BorderRadius.circular(14)),
              child: Text(ders.kisa, style: NarText.mono(13, color: c.avatarText)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(ders.dersKodu, style: NarText.mono(12, color: c.muted)),
                  if (ders.yerel) ...[
                    const SizedBox(width: 8),
                    Rozet('Sunucuya gitmedi', renk: c.muted, zemin: c.chip),
                  ],
                ]),
                const SizedBox(height: 3),
                Text(ders.dersAdi,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.text)),
                const SizedBox(height: 3),
                Text.rich(TextSpan(style: TextStyle(fontSize: 13, color: c.muted), children: [
                  const TextSpan(text: 'Bugün '),
                  TextSpan(text: bugun?.toString() ?? '…', style: TextStyle(fontWeight: FontWeight.w700, color: c.text)),
                  const TextSpan(text: ' kişi'),
                ])),
              ]),
            ),
            Icon(Icons.chevron_right, color: c.muted),
          ]),
        ),
      ),
    );
  }
}

class _DersEkleSheet extends StatefulWidget {
  const _DersEkleSheet();

  @override
  State<_DersEkleSheet> createState() => _DersEkleSheetState();
}

class _DersEkleSheetState extends State<_DersEkleSheet> {
  final _kod = TextEditingController();
  final _ad = TextEditingController();
  String? _hata;
  bool _gonderiliyor = false;

  @override
  void dispose() {
    _kod.dispose();
    _ad.dispose();
    super.dispose();
  }

  Future<void> _kaydet() async {
    if (_kod.text.trim().isEmpty || _ad.text.trim().isEmpty) {
      setState(() => _hata = 'Ders kodu ve adı gerekli.');
      return;
    }
    setState(() {
      _gonderiliyor = true;
      _hata = null;
    });
    try {
      // Önce telefona yazılır (internet gerekmez); sunucuya senkronda gider ve gerçek numarasını alır.
      final api = apiOf(context);
      await YoklamaKuyrugu.instance.dersEkle(_kod.text.trim(), _ad.text.trim());
      unawaited(YoklamaKuyrugu.instance.gonder(api).then((_) {}, onError: (_) {}));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      // Örn. "Bu ders koduna ait bir ders zaten var: BİL 301"
      if (mounted) setState(() => _hata = e.toString());
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Yeni ders', style: NarText.display(24, color: c.text)),
        const SizedBox(height: 16),
        TextField(controller: _kod, decoration: const InputDecoration(labelText: 'Ders kodu', hintText: 'BİL 301')),
        const SizedBox(height: 12),
        TextField(controller: _ad, decoration: const InputDecoration(labelText: 'Ders adı')),
        if (_hata != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: c.errBg, borderRadius: BorderRadius.circular(12)),
            child: Text(_hata!, style: TextStyle(color: c.err, fontSize: 14)),
          ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          height: 52,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.brightButton, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            onPressed: _gonderiliyor ? null : _kaydet,
            child: Text(_gonderiliyor ? 'Kaydediliyor…' : 'Kaydet', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white)),
          ),
        ),
      ]),
    );
  }
}
