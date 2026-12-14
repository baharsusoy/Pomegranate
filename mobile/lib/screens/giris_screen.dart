import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../auth/hesap.dart';
import '../kuyruk.dart';
import '../models/models.dart';
import '../settings.dart';
import '../theme/app_theme.dart';
import '../widgets/nar_widgets.dart';

/// Token süresi dolduysa / 401 geldiyse giriş ekranını üstte açar. Giriş yapılırsa true.
Future<bool> tekrarGirisYap(BuildContext context) async {
  final r = await Navigator.of(context).push<bool>(
    MaterialPageRoute(builder: (_) => const GirisScreen(tekrar: true), fullscreenDialog: true),
  );
  return r ?? false;
}

/// Öğretmen girişi ve kaydı.
///
/// * İlk açılışta (telefonda hesap yokken) uygulamanın kök ekranıdır.
/// * [tekrar]: hesap var ama token geçersiz; senkron için tekrar giriş. Başka bir hesapla girilirse
///   telefondaki veritabanı o hesabınkine geçer (öncekinin bekleyen değişiklikleri kendi dosyasında
///   kalır, o hesapla girince gönderilir).
class GirisScreen extends StatefulWidget {
  const GirisScreen({super.key, this.tekrar = false});
  final bool tekrar;

  @override
  State<GirisScreen> createState() => _GirisScreenState();
}

enum _Mod { giris, kayit }

class _GirisScreenState extends State<GirisScreen> {
  _Mod _mod = _Mod.giris;
  final _kullanici = TextEditingController(text: Hesap.instance.hoca?.kullaniciAdi ?? '');
  final _sifre = TextEditingController();
  final _ad = TextEditingController();
  final _email = TextEditingController();
  late final TextEditingController _url;
  bool _sunucuAcik = false;
  bool _gonderiliyor = false;
  bool _sifreGizli = true;
  String? _hata;

  List<Ders>? _bostaDersler;
  String? _dersHata;
  final Set<int> _secili = {};

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: AppScope.read(context).backendUrl);
  }

  @override
  void dispose() {
    _kullanici.dispose();
    _sifre.dispose();
    _ad.dispose();
    _email.dispose();
    _url.dispose();
    super.dispose();
  }

  ApiClient get _api {
    final s = AppScope.read(context);
    if (_url.text.trim().isNotEmpty && _url.text.trim() != s.backendUrl) s.backendUrl = _url.text;
    return ApiClient(s.backendUrl);
  }

  Future<void> _dersleriYukle() async {
    setState(() {
      _bostaDersler = null;
      _dersHata = null;
    });
    try {
      final l = await _api.bostaDersler();
      if (mounted) {
        setState(() {
          _bostaDersler = l;
          _secili.removeWhere((id) => !l.any((d) => d.dersId == id));
        });
      }
    } catch (e) {
      if (mounted) setState(() => _dersHata = e.toString());
    }
  }

  void _modSec(_Mod m) {
    setState(() {
      _mod = m;
      _hata = null;
    });
    if (m == _Mod.kayit && _bostaDersler == null) _dersleriYukle();
  }

  Future<void> _gonder() async {
    final k = _kullanici.text.trim();
    final s = _sifre.text;
    if (k.isEmpty || s.isEmpty || (_mod == _Mod.kayit && _ad.text.trim().isEmpty)) {
      setState(() => _hata = _mod == _Mod.kayit ? 'Ad soyad, kullanıcı adı ve şifre gerekli.' : 'Kullanıcı adı ve şifre gerekli.');
      return;
    }
    if (_mod == _Mod.kayit && s.length < 6) {
      setState(() => _hata = 'Şifre en az 6 karakter olmalı.');
      return;
    }
    setState(() {
      _gonderiliyor = true;
      _hata = null;
    });
    try {
      final api = _api;
      final g = _mod == _Mod.giris
          ? await api.girisYap(k, s)
          : await api.kayitOl(
              adSoyad: _ad.text.trim(),
              kullaniciAdi: k,
              sifre: s,
              email: _email.text.trim(),
              dersIdListesi: _secili.toList(),
            );
      if (!mounted) return;
      if (!await _hesabaGec(g)) return;
      if (mounted && widget.tekrar) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _hata = e.baglanti
          ? '${e.message}\nSunucu adresini kontrol edin.'
          : e.yetkisiz && _mod == _Mod.giris
              ? 'Kullanıcı adı ya da şifre hatalı (ya da hesap pasif).'
              : e.message);
      if (e.cakisma && _mod == _Mod.kayit) _dersleriYukle(); // seçilen ders bu arada alınmış olabilir
    } catch (e) {
      if (mounted) setState(() => _hata = e.toString());
    } finally {
      if (mounted) setState(() => _gonderiliyor = false);
    }
  }

  /// Hesabın veritabanını açar ve girişi kaydeder. Başka hesaba geçişte onay ister.
  Future<bool> _hesabaGec(GirisSonucu g) async {
    final kuyruk = YoklamaKuyrugu.instance;
    final onceki = Hesap.instance.hoca;
    if (onceki != null && onceki.hocaId != g.hoca.hocaId) {
      final n = kuyruk.acik ? kuyruk.bekleyenSayisi : 0;
      final tamam = await onayla(
        context,
        'Başka hesap',
        '${g.hoca.adSoyad} olarak giriş yapılıyor. Telefondaki ${onceki.adSoyad} hesabının verileri silinmez'
            '${n > 0 ? '; gönderilmemiş $n değişikliği o hesapla tekrar girince gönderilir' : ''}.',
        evet: 'Devam',
      );
      if (!tamam) return false;
    }
    if (!kuyruk.acik || kuyruk.hocaId != g.hoca.hocaId) {
      await kuyruk.yukle(hoca: g.hoca);
    } else {
      await kuyruk.db.hocaYaz(g.hoca);
    }
    await Hesap.instance.girisYapildi(g);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final kayit = _mod == _Mod.kayit;
    return Scaffold(
      backgroundColor: c.page,
      body: Column(children: [
        NarHeader(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          gap: 14,
          children: [
            if (widget.tekrar) const GeriSatiri(),
            Row(children: [
              Image.asset('assets/images/nar.png', width: 44, height: 44),
              const SizedBox(width: 12),
              Expanded(child: Text('Pomegranate', style: NarText.display(30, color: c.headerText))),
            ]),
            Text(
              widget.tekrar
                  ? 'Oturumun süresi doldu. Telefondaki kayıtlar duruyor; göndermek için tekrar giriş yapın.'
                  : 'Yüz tanımalı yoklama · öğretmen girişi',
              style: TextStyle(color: c.headerMuted, fontSize: 14),
            ),
          ],
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 32), children: [
            if (!widget.tekrar) ...[
              Parcali<_Mod>(
                secili: _mod,
                secenekler: const {_Mod.giris: 'Giriş yap', _Mod.kayit: 'Kayıt ol'},
                onSec: _modSec,
              ),
              const SizedBox(height: 20),
            ],
            if (kayit) ...[
              TextField(controller: _ad, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Ad soyad')),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _kullanici,
              autocorrect: false,
              decoration: InputDecoration(labelText: 'Kullanıcı adı', helperText: kayit ? '3–50 karakter, boşluksuz' : null),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _sifre,
              obscureText: _sifreGizli,
              decoration: InputDecoration(
                labelText: 'Şifre',
                helperText: kayit ? 'En az 6 karakter' : null,
                suffixIcon: IconButton(
                  icon: Icon(_sifreGizli ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _sifreGizli = !_sifreGizli),
                ),
              ),
              onSubmitted: (_) => kayit ? null : _gonder(),
            ),
            if (kayit) ...[
              const SizedBox(height: 12),
              TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-posta (isteğe bağlı)')),
              const SizedBox(height: 20),
              _dersSecimi(c),
            ],
            if (_hata != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: c.errBg, borderRadius: BorderRadius.circular(12)),
                child: Text(_hata!, style: TextStyle(color: c.err, fontSize: 14)),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: c.brightButton, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: _gonderiliyor ? null : _gonder,
                child: Text(
                  _gonderiliyor ? 'Bekleyin…' : (kayit ? 'Kayıt ol' : 'Giriş yap'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
                ),
              ),
            ),
            const SizedBox(height: 20),
            InkWell(
              onTap: () => setState(() => _sunucuAcik = !_sunucuAcik),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Icon(Icons.dns_outlined, size: 18, color: c.muted),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Sunucu: ${AppScope.of(context).backendUrl}', style: TextStyle(color: c.muted, fontSize: 13))),
                  Icon(_sunucuAcik ? Icons.expand_less : Icons.expand_more, color: c.muted),
                ]),
              ),
            ),
            if (_sunucuAcik)
              TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Sunucu adresi', hintText: 'http://192.168.1.24:8080'),
                onSubmitted: (v) {
                  AppScope.read(context).backendUrl = v;
                  if (_mod == _Mod.kayit) _dersleriYukle();
                },
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _dersSecimi(NarColors c) {
    final l = _bostaDersler;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('Derslerim', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text))),
        IconButton(icon: Icon(Icons.refresh, color: c.muted), onPressed: _dersleriYukle, tooltip: 'Yenile'),
      ]),
      Text('Henüz sahibi olmayan derslerden verdiklerinizi seçin. Sonra da ekleyebilirsiniz.',
          style: TextStyle(fontSize: 13, color: c.muted)),
      const SizedBox(height: 8),
      if (_dersHata != null)
        Text(_dersHata!, style: TextStyle(color: c.err, fontSize: 13))
      else if (l == null)
        const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
      else if (l.isEmpty)
        Text('Boşta ders yok.', style: TextStyle(color: c.muted, fontSize: 13))
      else
        for (final d in l)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _secili.contains(d.dersId),
            onChanged: (v) => setState(() => v == true ? _secili.add(d.dersId) : _secili.remove(d.dersId)),
            title: Text(d.dersAdi, style: TextStyle(color: c.text)),
            subtitle: Text(d.dersKodu, style: NarText.mono(13, color: c.muted)),
          ),
    ]);
  }
}
