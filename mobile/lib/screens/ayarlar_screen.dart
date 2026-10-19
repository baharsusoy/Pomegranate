import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../settings.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';

/// 7 · Ayarlar — sunucu adresi, bağlantı testi (/actuator/health), eşleşme eşiği,
/// yüz verilerini yenile (GET /students) ve tema (varsayılan Hibrit).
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

  @override
  void dispose() {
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
