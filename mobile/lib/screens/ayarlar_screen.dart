import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../auth/hesap.dart';
import '../kuyruk.dart';
import '../models/models.dart';
import '../settings.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';
import 'giris_screen.dart';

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
    Hesap.instance.addListener(_kuyrukDegisti);
    _vektorSay();
  }

  void _kuyrukDegisti() {
    if (mounted) setState(() {});
  }

  /// Tek tuş sync: sunucudan ders/öğrenci/geçmiş çek, bekleyen yoklamaları gönder.
  Future<void> _senkronize() async {
    await senkronizeEt(context);
    await _vektorSay();
  }

  @override
  void dispose() {
    _kuyruk.removeListener(_kuyrukDegisti);
    Hesap.instance.removeListener(_kuyrukDegisti);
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

  /// Yüz verilerini yenilemek = sync (öğrenciler vektörleriyle birlikte telefona iner).
  Future<void> _yenile() async {
    setState(() => _yenileniyor = true);
    await senkronizeEt(context);
    await _vektorSay();
    if (mounted) setState(() => _yenileniyor = false);
  }

  /// Telefondaki öğrencilerden yüzü kayıtlı olanların sayısı.
  Future<void> _vektorSay() async {
    if (!_kuyruk.acik) return;
    final l = await _kuyruk.ogrenciler();
    if (!mounted) return;
    setState(() {
      _vektorSayisi = l.where((o) => o.vektor != null).length;
      _sonEsitleme = _kuyruk.onbellekZamani;
    });
  }

  Future<void> _cikis() async {
    final n = _kuyruk.bekleyenSayisi;
    if (!await onayla(
      context,
      'Çıkış yap',
      n > 0
          ? 'Sunucuya gönderilmemiş $n değişiklik var. Telefondan silinmez; aynı hesapla tekrar girince gönderilir. Çıkılsın mı?'
          : 'Telefondaki veriler silinmez; aynı hesapla tekrar girince kaldığın yerden devam edersin.',
      evet: 'Çıkış yap',
    )) {
      return;
    }
    // Önce hesap (ekranlar kapanır), sonra veritabanı.
    await Hesap.instance.cikis();
    await _kuyruk.kapat();
  }

  /// PUT /profile: ad soyad ve e-posta (boş e-posta sunucuda silinir).
  Future<void> _profilDuzenle() async {
    final h = Hesap.instance.hoca;
    if (h == null) return;
    if (!Hesap.instance.tokenGecerli && !await tekrarGirisYap(context)) return;
    if (!mounted) return;
    final ad = TextEditingController(text: h.adSoyad), eposta = TextEditingController(text: h.email ?? '');
    final tamam = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.nar.sheetBg,
        title: Text('Profili düzenle', style: NarText.display(20, color: context.nar.text)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: ad,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Ad soyad'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: eposta,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'E-posta (boş bırakılırsa silinir)'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Kaydet')),
        ],
      ),
    );
    final yeniAd = ad.text.trim(), yeniEposta = eposta.text.trim();
    ad.dispose();
    eposta.dispose();
    if (tamam != true || !mounted) return;
    if (yeniAd.isEmpty) {
      hataGoster(context, 'Ad soyad boş olamaz');
      return;
    }
    if (yeniEposta.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(yeniEposta)) {
      hataGoster(context, 'Geçerli bir e-posta girin');
      return;
    }
    try {
      final g = await apiOf(context).profilGuncelle(adSoyad: yeniAd, email: yeniEposta);
      await Hesap.instance.hocaGuncellendi(g);
      if (mounted) {
        setState(() {});
        bilgiGoster(context, 'Profil bilgileri güncellendi');
      }
    } catch (e) {
      if (mounted) hataGoster(context, cevrimiciHata(e, 'Profili güncellemek'));
    }
  }

  Future<void> _sifreDegistir() async {
    final mevcut = TextEditingController(), yeni = TextEditingController();
    final tamam = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.nar.sheetBg,
        title: Text('Şifre değiştir', style: NarText.display(20, color: context.nar.text)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: mevcut, obscureText: true, decoration: const InputDecoration(labelText: 'Mevcut şifre')),
          const SizedBox(height: 8),
          TextField(controller: yeni, obscureText: true, decoration: const InputDecoration(labelText: 'Yeni şifre (en az 6)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Değiştir')),
        ],
      ),
    );
    final m = mevcut.text, y = yeni.text;
    mevcut.dispose();
    yeni.dispose();
    if (tamam != true || !mounted) return;
    if (y.length < 6) {
      hataGoster(context, 'Yeni şifre en az 6 karakter olmalı');
      return;
    }
    try {
      await apiOf(context).sifreDegistir(m, y);
      if (mounted) bilgiGoster(context, 'Şifren değiştirildi');
    } catch (e) {
      if (mounted) hataGoster(context, cevrimiciHata(e, 'Şifre değiştirmek'));
    }
  }

  void _reddedilenleriGoster() {
    final c = context.nar;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => FractionallySizedBox(
        heightFactor: 0.7,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text('Sunucunun kabul etmedikleri', style: NarText.display(22, color: c.text)),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              itemCount: _kuyruk.reddedilen.length,
              separatorBuilder: (_, __) => Divider(height: 1, color: c.line),
              itemBuilder: (_, i) {
                final r = _kuyruk.reddedilen[i];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.aciklama, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                    const SizedBox(height: 2),
                    Text(r.hata ?? '', style: TextStyle(fontSize: 13, color: c.err)),
                  ]),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  Widget _hesapKarti(NarColors c) {
    final h = Hesap.instance.hoca;
    final gecerli = Hesap.instance.tokenGecerli;
    final bitis = Hesap.instance.tokenBitis;
    String iki(int n) => n.toString().padLeft(2, '0');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(color: c.chip, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Avatar(basHarfler(h?.adSoyad ?? '?')),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(h?.adSoyad ?? '', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text)),
              const SizedBox(height: 2),
              Text('${h?.kullaniciAdi ?? ''}${h?.admin == true ? ' · Yönetici' : ''}', style: NarText.mono(12, color: c.muted)),
              const SizedBox(height: 2),
              Text(
                gecerli
                    ? 'Oturum ${bitis == null ? 'açık' : '${tarihOrta(bitis)} ${iki(bitis.hour)}:${iki(bitis.minute)}\'e kadar geçerli'}'
                    : 'Oturumun süresi doldu · senkron için tekrar giriş yap',
                style: TextStyle(fontSize: 12, color: gecerli ? c.muted : c.err),
              ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 4, children: [
        if (!gecerli)
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: c.brightButton, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            onPressed: () => tekrarGirisYap(context),
            child: const Text('Tekrar giriş yap', style: TextStyle(color: Colors.white)),
          ),
        TextButton(onPressed: _profilDuzenle, child: Text('Profili düzenle', style: TextStyle(color: c.accent))),
        TextButton(onPressed: _sifreDegistir, child: Text('Şifre değiştir', style: TextStyle(color: c.accent))),
        TextButton(onPressed: _cikis, child: Text('Çıkış yap', style: TextStyle(color: c.danger))),
      ]),
    ]);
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
          const BolumBasligi('Hesap'),
          const SizedBox(height: 10),
          _hesapKarti(c),
          const SizedBox(height: 22),
          Divider(height: 1, color: c.line),
          const SizedBox(height: 22),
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
            value: s.onaySesi,
            onChanged: (v) => s.onaySesi = v,
            activeThumbColor: c.accent,
            title: Text('Onay sesi', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
            subtitle: Text(
              'Yoklamada bir öğrenci tanınıp VAR yazılınca kısa bir ses çalar. Yoklama ekranındaki hoparlör düğmesiyle de açılıp kapatılır.',
              style: TextStyle(fontSize: 12, color: c.muted),
            ),
          ),
          const SizedBox(height: 22),
          Divider(height: 1, color: c.line),
          const SizedBox(height: 22),
          const BolumBasligi('Senkronizasyon'),
          const SizedBox(height: 10),
          _SyncKarti(
            bekleyen: _kuyruk.acik ? _kuyruk.bekleyenSayisi : 0,
            reddedilen: _kuyruk.acik ? _kuyruk.reddedilen.length : 0,
            sonSync: _kuyruk.sonSync,
            onbellek: _kuyruk.onbellekZamani,
            gonderiliyor: _kuyruk.gonderiyor || _kuyruk.senkronizeEdiliyor,
            onSync: _senkronize,
            onReddedilenleriGor: _reddedilenleriGoster,
            onReddedilenleriSil: () async {
              if (await onayla(context, 'Reddedilenleri sil',
                  'Sunucunun kabul etmediği ${_kuyruk.reddedilen.length} değişiklik listeden silinsin mi? Sunucuya hiç gitmeyecekler.')) {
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
    required this.reddedilen,
    required this.sonSync,
    required this.onbellek,
    required this.gonderiliyor,
    required this.onSync,
    required this.onReddedilenleriGor,
    required this.onReddedilenleriSil,
  });

  final int bekleyen, reddedilen;
  final DateTime? sonSync, onbellek;
  final bool gonderiliyor;
  final VoidCallback onSync, onReddedilenleriGor, onReddedilenleriSil;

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
        'Dersler, öğrenciler, oturumlar ve yoklamalar telefondaki veritabanında (SQLite) durur. Sunucu kapalıyken de '
        'ders ekleyebilir, öğrenci kaydedebilir ve yoklama alabilirsin; değişiklikler sırayla sunucuya gider.',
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
                bekleyen == 0 ? 'Bekleyen değişiklik yok' : '$bekleyen değişiklik gönderilmeyi bekliyor',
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
      if (reddedilen > 0)
        _Uyari(
          metin: '$reddedilen değişikliği sunucu kabul etmedi (ör. ders başka öğretmenin, öğrenci silinmiş).',
          renk: c.err,
          zemin: c.errBg,
          eylem: 'Gör',
          onEylem: onReddedilenleriGor,
          eylem2: 'Sil',
          onEylem2: onReddedilenleriSil,
        ),
    ]);
  }
}

class _Uyari extends StatelessWidget {
  const _Uyari({
    required this.metin,
    required this.renk,
    required this.zemin,
    required this.eylem,
    required this.onEylem,
    this.eylem2,
    this.onEylem2,
  });
  final String metin, eylem;
  final String? eylem2;
  final Color renk, zemin;
  final VoidCallback onEylem;
  final VoidCallback? onEylem2;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Expanded(child: Text(metin, style: TextStyle(fontSize: 13, color: renk))),
            TextButton(onPressed: onEylem, child: Text(eylem, style: TextStyle(color: renk, fontWeight: FontWeight.w600))),
            if (eylem2 != null)
              TextButton(onPressed: onEylem2, child: Text(eylem2!, style: TextStyle(color: renk, fontWeight: FontWeight.w600))),
          ]),
        ),
      );
}
