import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../auth/hesap.dart';
import '../kuyruk.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';
import 'ders_detay_screen.dart';
import 'giris_screen.dart';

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
        const SizedBox(height: 4),
        TextButton.icon(
          onPressed: _gonderiliyor ? null : _bostaDersAl,
          icon: Icon(Icons.how_to_reg_outlined, size: 18, color: c.accent),
          label: Text('Sistemde olan, boştaki bir dersi üstüne al', style: TextStyle(color: c.accent)),
        ),
      ]),
    );
  }

  /// Dersi zaten sistemde olan ama hocası olmayan bir dersi seçtirir (POST /courses/{id}/claim).
  Future<void> _bostaDersAl() async {
    final alindi = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _BostaDersSheet(),
    );
    if (alindi == true && mounted) Navigator.pop(context, true);
  }
}

/// Boştaki (sahipsiz) dersler; birine dokununca sunucuda üstüne alınır ve telefona senkronlanır.
/// İnternet ister: sahiplik sunucuda belirlenir.
class _BostaDersSheet extends StatefulWidget {
  const _BostaDersSheet();

  @override
  State<_BostaDersSheet> createState() => _BostaDersSheetState();
}

class _BostaDersSheetState extends State<_BostaDersSheet> {
  List<Ders>? _dersler;
  String? _hata;
  int? _aliniyor; // dersId

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _yukle());
  }

  Future<void> _yukle() async {
    setState(() {
      _dersler = null;
      _hata = null;
    });
    try {
      final l = await apiOf(context).bostaDersler();
      if (mounted) setState(() => _dersler = l);
    } catch (e) {
      if (mounted) setState(() => _hata = cevrimiciHata(e, 'Boştaki dersleri görmek'));
    }
  }

  Future<void> _al(Ders d) async {
    if (!Hesap.instance.tokenGecerli && !await tekrarGirisYap(context)) return;
    if (!mounted) return;
    setState(() {
      _aliniyor = d.dersId;
      _hata = null;
    });
    try {
      final api = apiOf(context);
      await api.dersSahiplen(d.dersId);
      // Ders artık bu hocanın: telefondaki listeye gelmesi için senkronize et.
      final r = await YoklamaKuyrugu.instance.senkronize(api);
      if (!mounted) return;
      bilgiGoster(context, r.hata == null ? '${d.dersKodu} artık sizin dersiniz' : '${d.dersKodu} alındı · ${r.ozet}');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _hata = e.message);
      if (e.cakisma || e.bulunamadi) await _yukle(); // bu arada başkası almış ya da ders silinmiş
    } catch (e) {
      if (mounted) setState(() => _hata = cevrimiciHata(e, 'Dersi almak'));
    } finally {
      if (mounted) setState(() => _aliniyor = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final l = _dersler;
    return FractionallySizedBox(
      heightFactor: 0.7,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
          child: Text('Boştaki dersler', style: NarText.display(24, color: c.text)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text('Henüz bir öğretmene atanmamış dersler. Seçtiğiniz ders sizin hesabınıza bağlanır.',
              style: TextStyle(fontSize: 13, color: c.muted)),
        ),
        if (_hata != null)
          Container(
            margin: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: c.errBg, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(child: Text(_hata!, style: TextStyle(color: c.err, fontSize: 14))),
              if (l == null) TextButton(onPressed: _yukle, child: Text('Tekrar dene', style: TextStyle(color: c.err))),
            ]),
          ),
        Expanded(
          child: l == null
              ? (_hata == null ? const Center(child: CircularProgressIndicator()) : const SizedBox.shrink())
              : l.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text('Şu an boşta ders yok. Yeni ders ekleyebilirsiniz.',
                            textAlign: TextAlign.center, style: TextStyle(color: c.muted)),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      itemCount: l.length,
                      separatorBuilder: (_, __) => Divider(height: 1, color: c.line),
                      itemBuilder: (_, i) {
                        final d = l[i];
                        final buMu = _aliniyor == d.dersId;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(d.dersAdi, style: TextStyle(fontWeight: FontWeight.w600, color: c.text)),
                          subtitle: Text(d.dersKodu, style: NarText.mono(13, color: c.muted)),
                          trailing: buMu
                              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                              : FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: c.brightButton,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                  onPressed: _aliniyor != null ? null : () => _al(d),
                                  child: const Text('Al', style: TextStyle(color: Colors.white)),
                                ),
                        );
                      },
                    ),
        ),
      ]),
    );
  }
}
