import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../kuyruk.dart';
import '../models/models.dart';
import '../settings.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';

/// 7 · Ayarlar — sunucu adresi, bağlantı testi (/actuator/health), eşleşme eşiği,
/// yüz verilerini yenile (GET /students), canlılık kontrolü, çevrimdışı kuyruk ve tema (varsayılan Hibrit).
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
  bool _kuyrukGonderiliyor = false;
  final _kuyruk = YoklamaKuyrugu.instance;

  @override
  void initState() {
    super.initState();
    _kuyruk.addListener(_kuyrukDegisti);
  }

  void _kuyrukDegisti() {
    if (mounted) setState(() {});
  }

  Future<void> _kuyruguGonder() async {
    setState(() => _kuyrukGonderiliyor = true);
    final (g, kalan) = await _kuyruk.gonder(apiOf(context));
    if (!mounted) return;
    setState(() => _kuyrukGonderiliyor = false);
    bilgiGoster(context, kalan == 0 ? '$g yoklama gönderildi' : '$g gönderildi, $kalan hâlâ bekliyor (bağlantı yok)');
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
          const BolumBasligi('Çevrimdışı yoklama'),
          const SizedBox(height: 10),
          _KuyrukKarti(
            bugunku: _kuyruk.bugunku.length,
            gunuGecmis: _kuyruk.gunuGecmis.length,
            onbellek: _kuyruk.onbellekZamani,
            gonderiliyor: _kuyrukGonderiliyor,
            onGonder: _kuyruguGonder,
            onEskileriSil: () async {
              if (await onayla(context, 'Gönderilemeyenleri sil',
                  'Günü geçtiği için gönderilemeyen ${_kuyruk.gunuGecmis.length} yoklama silinsin mi? Bunları ders detayından elle eklemen gerekir.')) {
                await _kuyruk.gunuGecmisleriSil();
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

class _KuyrukKarti extends StatelessWidget {
  const _KuyrukKarti({
    required this.bugunku,
    required this.gunuGecmis,
    required this.onbellek,
    required this.gonderiliyor,
    required this.onGonder,
    required this.onEskileriSil,
  });

  final int bugunku, gunuGecmis;
  final DateTime? onbellek;
  final bool gonderiliyor;
  final VoidCallback onGonder, onEskileriSil;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final saat = onbellek == null
        ? 'Yüz verileri henüz telefona alınmadı'
        : 'Yüz verileri telefonda · ${tarihOrta(onbellek!)} ${onbellek!.hour.toString().padLeft(2, '0')}:${onbellek!.minute.toString().padLeft(2, '0')}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(
        'Sunucuya ulaşılamazsa kiosk yine tanır; yoklamalar telefonda bekler ve bağlantı gelince aynı gün içinde gönderilir.',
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
                bugunku == 0 ? 'Bekleyen yoklama yok' : '$bugunku yoklama gönderilmeyi bekliyor',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text),
              ),
              const SizedBox(height: 2),
              Text(saat, style: TextStyle(fontSize: 12, color: c.muted)),
            ]),
          ),
          if (bugunku > 0)
            TextButton(
              onPressed: gonderiliyor ? null : onGonder,
              child: Text(gonderiliyor ? 'Gönderiliyor…' : 'Şimdi gönder',
                  style: TextStyle(color: c.accent, fontWeight: FontWeight.w600)),
            ),
        ]),
      ),
      if (gunuGecmis > 0) ...[
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: c.errBg, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Expanded(
              child: Text(
                '$gunuGecmis yoklama günü geçtiği için gönderilemedi (sunucu tarihi bugüne yazardı).',
                style: TextStyle(fontSize: 13, color: c.err),
              ),
            ),
            TextButton(onPressed: onEskileriSil, child: Text('Sil', style: TextStyle(color: c.err, fontWeight: FontWeight.w600))),
          ]),
        ),
      ],
    ]);
  }
}
