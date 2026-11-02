import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../kuyruk.dart';
import '../models/models.dart';
import '../settings.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';

/// 7 · Ayarlar — sunucu adresi, bağlantı testi (/actuator/health), eşleşme eşiği,
/// yüz verilerini yenile (GET /students), canlılık kontrolü, tek tuş senkronizasyon (SQLite ↔ sunucu) ve tema (varsayılan Hibrit).
class AyarlarScreen extends StatefulWidget {
  const AyarlarScreen({super.key});

  @override
  State<AyarlarScreen> createState() => _AyarlarScreenState();
}

class _AyarlarScreenState extends State<AyarlarScreen> {
  late final TextEditingController _url = TextEditingController(text: AppScope.read(context).backendUrl);
  String? _baglanti; // null: test edilmedi
  bool _baglantiOk = false;
  bool _test = false;
  int? _vektorSayisi;
  DateTime? _sonEsitleme;
  bool _yenileniyor = false;
  final _kuyruk = YoklamaKuyrugu.instance;

  @override
  void initState() {
    super.initState();
    _kuyruk.addListener(_kuyrukDegisti);
  }

  void _kuyrukDegisti() {
    if (mounted) setState(() {});
  }

  /// Tek tuş sync: sunucudan ders/öğrenci çek, bekleyen yoklamaları gönder.
  Future<void> _senkronize() async {
    final r = await _kuyruk.senkronize(apiOf(context));
    if (!mounted) return;
    if (r.hata != null && r.dersSayisi == null) {
      hataGoster(context, r.hata!);
    } else {
      bilgiGoster(context, r.ozet);
    }
  }

  @override
  void dispose() {
    _kuyruk.removeListener(_kuyrukDegisti);
    _url.dispose();
    super.dispose();
  }

  void _urlKaydet() {
    final s = AppScope.read(context);
    if (_url.text.trim() != s.backendUrl) s.backendUrl = _url.text;
  }

  Future<void> _testEt() async {
    _urlKaydet();
    setState(() => _test = true);
    try {
      final ms = await ApiClient(AppScope.read(context).backendUrl).ping();
      setState(() {
        _baglantiOk = true;
        _baglanti = 'Bağlı · $ms ms';
      });
    } catch (e) {
      setState(() {
        _baglantiOk = false;
        _baglanti = e.toString();
      });
    } finally {
      if (mounted) setState(() => _test = false);
    }
  }

  Future<void> _yenile() async {
    setState(() => _yenileniyor = true);
    try {
      final l = await apiOf(context).ogrenciler();
      await _kuyruk.ogrencileriSakla(l); // çevrimdışı kiosk için
      if (!mounted) return;
      setState(() {
        _vektorSayisi = l.where((o) => o.vektor != null).length;
        _sonEsitleme = DateTime.now();
      });
    } catch (e) {
      if (mounted) hataGoster(context, e);
    } finally {
      if (mounted) setState(() => _yenileniyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final s = AppScope.of(context);
    final saat = _sonEsitleme == null
        ? 'Henüz eşitlenmedi'
        : 'Son eşitleme ${_sonEsitleme!.hour.toString().padLeft(2, '0')}:${_sonEsitleme!.minute.toString().padLeft(2, '0')}';

    return Column(children: [
      NarHeader(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 22),
        children: [
          HeaderTitle(
            ust: 'Pomegranate · v0.1',
            baslik: 'Ayarlar',
            trailing: Image.asset('assets/images/nar.png', width: 56, height: 56, semanticLabel: 'Pomegranate logosu'),
          ),
        ],
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 24), children: [
          const BolumBasligi('Sunucu'),
          const SizedBox(height: 10),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            style: NarText.mono(15, color: c.text),
            decoration: const InputDecoration(labelText: 'Backend adresi', hintText: 'http://192.168.1.24:8080'),
            onSubmitted: (_) => _urlKaydet(),
            onTapOutside: (_) {
              FocusScope.of(context).unfocus();
              _urlKaydet();
            },
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: _baglanti == null
                  ? Text('Telefon ve laptop aynı Wi-Fi ağında olmalı.', style: TextStyle(fontSize: 13, color: c.muted))
                  : Row(children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: _baglantiOk ? c.ok : c.err, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(_baglanti!,
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _baglantiOk ? c.ok : c.err)),
                      ),
                    ]),
            ),
            const SizedBox(width: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: c.page == NarColors.bordo ? c.card : NarColors.bordo,
                foregroundColor: NarColors.acikPembe,
                minimumSize: const Size(0, 40),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _test ? null : _testEt,
              child: Text(_test ? 'Test ediliyor…' : 'Bağlantıyı test et'),
            ),
          ]),
          const SizedBox(height: 22),
          Divider(height: 1, color: c.line),
          const SizedBox(height: 22),
          const BolumBasligi('Yüz tanıma'),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Text('Eşleşme eşiği', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text))),
            Text(s.esik.toStringAsFixed(2), style: NarText.mono(15, color: c.accent)),
          ]),
          Slider(
            value: s.esik,
            min: 0.5,
            max: 0.95,
            divisions: 45,
            label: s.esik.toStringAsFixed(2),
            onChanged: (v) => s.esik = double.parse(v.toStringAsFixed(2)),
          ),
          Row(children: [
            Text('Esnek', style: TextStyle(fontSize: 12, color: c.muted)),
            const Spacer(),
            Text('Katı', style: TextStyle(fontSize: 12, color: c.muted)),
          ]),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: c.page == NarColors.bordo ? c.card : NarColors.bordo,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    _vektorSayisi == null ? 'Yüz vektörleri' : '$_vektorSayisi yüz vektörü yüklü',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: NarColors.acikPembe),
                  ),
                  const SizedBox(height: 2),
                  Text(saat, style: const TextStyle(fontSize: 13, color: NarColors.gulKurusu)),
                ]),
              ),
              Semantics(
                button: true,
                label: 'Yüz verilerini yenile',
                child: Material(
                  color: NarColors.parlakNar,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _yenileniyor ? null : _yenile,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: _yenileniyor
                          ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.refresh, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: s.canlilik,
            onChanged: (v) => s.canlilik = v,
            activeThumbColor: c.accent,
            title: Text('Canlılık kontrolü', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
            subtitle: Text(
              'Tanınan öğrenciden gözlerini kısaca kapatıp açması istenir. Fotoğrafla kandırmayı önler, yoklamayı biraz yavaşlatır.',
              style: TextStyle(fontSize: 12, color: c.muted),
            ),
          ),
          const SizedBox(height: 22),
          Divider(height: 1, color: c.line),
          const SizedBox(height: 22),
          const BolumBasligi('Senkronizasyon'),
          const SizedBox(height: 10),
          _SyncKarti(
            bekleyen: _kuyruk.hepsi.length,
            eskiBekleyen: _kuyruk.eskilerGonderilebilir ? 0 : _kuyruk.gunuGecmis.length,
            reddedilen: _kuyruk.reddedilen.length,
            sonSync: _kuyruk.sonSync,
            onbellek: _kuyruk.onbellekZamani,
            gonderiliyor: _kuyruk.gonderiyor,
            onSync: _senkronize,
            onEskileriSil: () async {
              if (await onayla(context, 'Eski yoklamaları sil',
                  'Önceki günlerden kalan ${_kuyruk.gunuGecmis.length} yoklama telefondan silinsin mi? Sunucuya hiç gitmeyecekler.')) {
                await _kuyruk.gunuGecmisleriSil();
              }
            },
            onReddedilenleriSil: () async {
              if (await onayla(context, 'Reddedilenleri sil',
                  'Sunucunun kabul etmediği ${_kuyruk.reddedilen.length} yoklama telefondan silinsin mi?')) {
                await _kuyruk.reddedilenleriSil();
              }
            },
          ),
          const SizedBox(height: 22),
          Divider(height: 1, color: c.line),
          const SizedBox(height: 22),
          const BolumBasligi('Görünüm'),
          const SizedBox(height: 10),
          Parcali<TemaSecimi>(
            secenekler: const {TemaSecimi.hibrit: 'Hibrit', TemaSecimi.koyu: 'Koyu', TemaSecimi.sistem: 'Sistem'},
            secili: s.tema,
            onSec: (t) => s.tema = t,
          ),
        ]),
      ),
    ]);
  }
}

class _SyncKarti extends StatelessWidget {
  const _SyncKarti({
    required this.bekleyen,
    required this.eskiBekleyen,
    required this.reddedilen,
    required this.sonSync,
    required this.onbellek,
    required this.gonderiliyor,
    required this.onSync,
    required this.onEskileriSil,
    required this.onReddedilenleriSil,
  });

  final int bekleyen, eskiBekleyen, reddedilen;
  final DateTime? sonSync, onbellek;
  final bool gonderiliyor;
  final VoidCallback onSync, onEskileriSil, onReddedilenleriSil;

  String _zaman(DateTime d) => '${tarihOrta(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final alt = sonSync != null
        ? 'Son senkronizasyon · ${_zaman(sonSync!)}'
        : onbellek != null
            ? 'Veriler telefonda · ${_zaman(onbellek!)}'
            : 'Henüz senkronize edilmedi';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        'Dersler, öğrenciler ve yoklamalar telefondaki veritabanında (SQLite) durur. İnternet yokken de yoklama alınır; '
        'tek tuşla sunucuyla eşitlenir.',
        style: TextStyle(fontSize: 13, height: 1.4, color: c.muted),
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(color: c.chip, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                bekleyen == 0 ? 'Bekleyen yoklama yok' : '$bekleyen yoklama gönderilmeyi bekliyor',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text),
              ),
              const SizedBox(height: 2),
              Text(alt, style: TextStyle(fontSize: 12, color: c.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: c.page == NarColors.bordo ? c.card : NarColors.bordo,
              foregroundColor: NarColors.acikPembe,
              minimumSize: const Size(0, 40),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: gonderiliyor ? null : onSync,
            icon: gonderiliyor
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: NarColors.acikPembe))
                : const Icon(Icons.sync, size: 18),
            label: Text(gonderiliyor ? 'Eşitleniyor…' : 'Senkronize et'),
          ),
        ]),
      ),
      if (eskiBekleyen > 0)
        _Uyari(
          metin: '$eskiBekleyen yoklama önceki günlerden. Sunucuya toplu sync eklenince kendi tarihleriyle gönderilecek.',
          renk: c.muted,
          zemin: c.chip,
          eylem: 'Sil',
          onEylem: onEskileriSil,
        ),
      if (reddedilen > 0)
        _Uyari(
          metin: '$reddedilen yoklamayı sunucu kabul etmedi (ör. öğrenci ya da ders silinmiş).',
          renk: c.err,
          zemin: c.errBg,
          eylem: 'Sil',
          onEylem: onReddedilenleriSil,
        ),
    ]);
  }
}

class _Uyari extends StatelessWidget {
  const _Uyari({required this.metin, required this.renk, required this.zemin, required this.eylem, required this.onEylem});
  final String metin, eylem;
  final Color renk, zemin;
  final VoidCallback onEylem;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Expanded(child: Text(metin, style: TextStyle(fontSize: 13, color: renk))),
            TextButton(onPressed: onEylem, child: Text(eylem, style: TextStyle(color: renk, fontWeight: FontWeight.w600))),
          ]),
        ),
      );
}
