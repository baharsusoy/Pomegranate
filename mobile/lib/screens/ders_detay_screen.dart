import 'package:flutter/material.dart';

import '../kuyruk.dart';
import '../models/models.dart';
import '../rapor/oturum_paylas.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';
import 'ders_ogrencileri_screen.dart';
import 'gezici_screen.dart';
import 'rapor_screen.dart';

enum _Gorunum { bugun, tarih, tumu }

/// 2 · Ders detayı — yoklama listeleri telefondaki veritabanından okunur.
/// Kayıt silme internetsiz yapılır (sunucuya senkronda gider). Ders silme sunucu ister: bağlı bütün
/// oturum ve yoklamalar sunucudan da silinir, geri alınamaz (telefonda oluşturulup gönderilmemiş
/// ders internetsiz silinir).
class DersDetayScreen extends StatefulWidget {
  const DersDetayScreen({super.key, required this.ders});

  final Ders ders;

  @override
  State<DersDetayScreen> createState() => _DersDetayScreenState();
}

class _DersDetayScreenState extends State<DersDetayScreen> {
  final _kuyruk = YoklamaKuyrugu.instance;
  _Gorunum _gorunum = _Gorunum.bugun;
  DateTime _tarih = DateTime.now();
  List<YoklamaKaydi>? _liste;

  /// Derse kayıtlı öğrenciler (boşsa derse kimse atanmamış: gelmeyenler hesaplanmaz).
  List<Ogrenci> _kayitli = [];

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

  /// Sadece telefondaki veritabanından okur (sunucudaki geçmiş + telefonda bekleyenler).
  Future<void> _yukle() async {
    if (!_kuyruk.acik) return;
    final id = widget.ders.dersId;
    final l = switch (_gorunum) {
      _Gorunum.bugun => await _kuyruk.kayitlar(dersId: id, gun: DateTime.now()),
      _Gorunum.tarih => await _kuyruk.kayitlar(dersId: id, gun: _tarih),
      _Gorunum.tumu => await _kuyruk.kayitlar(dersId: id),
    };
    final kayitli = await _kuyruk.dersOgrencileri(id);
    if (mounted) {
      setState(() {
        _liste = l;
        _kayitli = kayitli;
      });
    }
  }

  Future<void> _gorunumSec(_Gorunum g) async {
    if (g == _Gorunum.tarih) {
      final t = await showDatePicker(
        context: context,
        initialDate: _tarih,
        firstDate: DateTime(2024),
        lastDate: DateTime.now(),
      );
      if (t == null) return;
      _tarih = t;
    }
    setState(() => _gorunum = g);
    _yukle();
  }

  Future<void> _kayitSil(YoklamaKaydi k) async {
    final oturumlar = k.oturumlar.length > 1 ? ' (${k.oturumlar.join(', ')})' : '';
    if (!await onayla(context, 'Kaydı sil', '${k.adSoyad} için ${tarihOrta(k.tarih)} yoklaması$oturumlar silinsin mi?')) return;
    if (!mounted) return;
    try {
      // Telefondan hemen silinir; sunucudaki kayıt için silme işlemi sıraya girer.
      await _kuyruk.kayitSil(k);
    } catch (e) {
      if (mounted) hataGoster(context, e);
    }
  }

  Future<void> _dersSil() async {
    if (!await onayla(
      context,
      'Dersi sil',
      '${widget.ders.dersKodu} ve bu derse ait TÜM yoklama kayıtları silinsin mi? Bu işlem geri alınamaz.',
    )) {
      return;
    }
    if (!mounted) return;
    try {
      final n = await _kuyruk.dersSil(apiOf(context), widget.ders);
      if (!mounted) return;
      bilgiGoster(context, '${widget.ders.dersKodu} silindi${n > 0 ? ' ($n yoklama kaydıyla birlikte)' : ''}');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) hataGoster(context, cevrimiciHata(e, 'Ders silmek'));
    }
  }

  /// Bugün / seçili tarih görünümünde, derse kayıtlı olup yoklaması olmayanlar.
  /// Tüm geçmiş görünümünde ya da derse kimse atanmamışsa null.
  List<Ogrenci>? get _gelmeyenler {
    if (_gorunum == _Gorunum.tumu || _kayitli.isEmpty || _liste == null) return null;
    final gelen = {for (final k in _liste!) k.ogrenciNo};
    return _kayitli.where((o) => !gelen.contains(o.ogrenciNo)).toList();
  }

  Widget _gelmeyenSatiri(BuildContext context, int i) {
    final c = context.nar;
    final g = _gelmeyenler!;
    if (i == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(0, 18, 0, 6),
        child: Text('Gelmeyenler · ${g.length}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text)),
      );
    }
    final o = g[i - 1];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Avatar(o.bas),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(o.adSoyad, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.muted)),
            const SizedBox(height: 2),
            Text(o.ogrenciNo, style: NarText.mono(12, color: c.muted)),
          ]),
        ),
        Rozet('Yok', renk: c.err, zemin: c.errBg),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final baslik = switch (_gorunum) {
      _Gorunum.bugun => '${tarihOrta(DateTime.now())} · katılanlar',
      _Gorunum.tarih => '${tarihOrta(_tarih)} · katılanlar',
      _Gorunum.tumu => 'Tüm kayıtlar',
    };

    return Scaffold(
      body: Column(children: [
        NarHeader(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
          gap: 6,
          children: [
            GeriSatiri(
              sag: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  tooltip: 'Kayıtlı öğrenciler',
                  onPressed: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => DersOgrencileriScreen(ders: widget.ders))),
                  icon: Icon(Icons.group_outlined, color: c.headerMuted),
                ),
                IconButton(
                  tooltip: "Oturumları Excel'e aktar",
                  onPressed: () => oturumExceliniPaylas(context, widget.ders),
                  icon: Icon(Icons.table_view_outlined, color: c.headerMuted),
                ),
                IconButton(
                  tooltip: 'Devam raporu',
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => RaporScreen(ders: widget.ders))),
                  icon: Icon(Icons.insights_outlined, color: c.headerMuted),
                ),
                IconButton(
                  tooltip: 'Dersi sil',
                  onPressed: _dersSil,
                  icon: Icon(Icons.delete_outline, color: c.headerMuted),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.ders.dersKodu, style: NarText.mono(13, color: c.headerAccent)),
                const SizedBox(height: 6),
                Text(widget.ders.dersAdi, style: NarText.display(30, color: c.headerText)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
              child: Material(
                color: c.brightButton,
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => GeziciScreen(ders: widget.ders)));
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(color: const Color(0x2EFFFFFF), borderRadius: BorderRadius.circular(14)),
                        child: const Icon(Icons.center_focus_strong_outlined, color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Yoklamayı başlat', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600)),
                          SizedBox(height: 2),
                          Text('Telefonu gezdir, kadrajdaki herkes taranır', style: TextStyle(color: Colors.white, fontSize: 13)),
                        ]),
                      ),
                      const Icon(Icons.chevron_right, color: Colors.white),
                    ]),
                  ),
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
          child: Parcali<_Gorunum>(
            secenekler: const {_Gorunum.bugun: 'Bugün', _Gorunum.tarih: 'Tarih seç', _Gorunum.tumu: 'Tüm geçmiş'},
            secili: _gorunum,
            onSec: _gorunumSec,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Expanded(child: Text(baslik, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text))),
            Text(_liste?.length.toString() ?? '', style: NarText.display(22, color: c.accent)),
            if (_gelmeyenler != null) Text(' / ${_kayitli.length}', style: TextStyle(fontSize: 14, color: c.muted)),
          ]),
        ),
        Expanded(
          child: _liste == null
                  ? Center(child: CircularProgressIndicator(color: c.accent))
                  : _liste!.isEmpty && (_gelmeyenler?.isEmpty ?? true)
                      ? const BosDurum(metin: 'Bu görünümde yoklama kaydı yok.')
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                          itemCount: _liste!.length + (_gelmeyenler?.isEmpty ?? true ? 0 : _gelmeyenler!.length + 1),
                          separatorBuilder: (_, __) => Divider(height: 1, color: c.line),
                          itemBuilder: (_, i) {
                            if (i >= _liste!.length) return _gelmeyenSatiri(context, i - _liste!.length);
                            final k = _liste![i];
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(children: [
                                Avatar(k.bas),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(k.adSoyad, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text)),
                                    const SizedBox(height: 2),
                                    Text(
                                      [
                                        k.ogrenciNo,
                                        if (_gorunum == _Gorunum.tumu) tarihOrta(k.tarih),
                                        if (k.oturumlar.isNotEmpty) k.oturumlar.join(', '),
                                      ].join(' · '),
                                      style: NarText.mono(12, color: c.muted),
                                    ),
                                  ]),
                                ),
                                if (k.bekliyor) Rozet('Bekliyor', renk: c.muted, zemin: c.chip),
                                IconButton(
                                  tooltip: 'Hatalı kaydı sil',
                                  onPressed: () => _kayitSil(k),
                                  icon: Icon(Icons.close, size: 20, color: c.muted),
                                ),
                              ]),
                            );
                          },
                        ),
        ),
      ]),
    );
  }
}
