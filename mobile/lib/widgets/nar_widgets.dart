import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../auth/hesap.dart';
import '../kuyruk.dart';
import '../screens/giris_screen.dart';
import '../settings.dart';
import '../theme/app_theme.dart';

/// Sunucu istemcisi: ayarlardaki adres + giriş yapan hocanın token'ı. 401 gelirse token silinir.
ApiClient apiOf(BuildContext context) => ApiClient(
      AppScope.read(context).backendUrl,
      token: Hesap.instance.token,
      yetkisizken: Hesap.instance.tokenGecersiz,
    );

void hataGoster(BuildContext context, Object e) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
}

void bilgiGoster(BuildContext context, String m) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
}

/// Tek tuş senkron + sonucu alt çubukta göster. Token yoksa/dolmuşsa giriş ekranını açar.
Future<SyncRaporu> senkronizeEt(BuildContext context) async {
  if (!Hesap.instance.tokenGecerli) {
    final girdi = await tekrarGirisYap(context);
    if (!girdi || !context.mounted) {
      return SyncRaporu(hata: 'Senkron için tekrar giriş yapın', girisGerekli: true);
    }
  }
  final r = await YoklamaKuyrugu.instance.senkronize(apiOf(context));
  if (context.mounted) bilgiGoster(context, r.ozet);
  return r;
}

/// İnternet gerektiren bir işlem bağlantı yüzünden yapılamadıysa anlaşılır mesaj.
String cevrimiciHata(Object e, String islem) {
  if (e is ApiException) {
    if (e.baglanti) return '$islem için sunucuya bağlantı gerekiyor';
    if (e.yetkisiz) return '$islem için tekrar giriş yapın';
  }
  return '$islem yapılamadı: $e';
}

Future<bool> onayla(BuildContext context, String baslik, String metin, {String evet = 'Sil'}) async {
  final c = context.nar;
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.sheetBg,
      title: Text(baslik, style: NarText.display(20, color: c.text)),
      content: Text(metin, style: TextStyle(color: c.muted)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Vazgeç', style: TextStyle(color: c.muted))),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(evet, style: TextStyle(color: c.danger, fontWeight: FontWeight.w600))),
      ],
    ),
  );
  return r ?? false;
}

/// Hibrit temanın imzası: alt köşeleri yuvarlak bordo başlık bloğu.
class NarHeader extends StatelessWidget {
  const NarHeader({super.key, required this.children, this.padding = const EdgeInsets.fromLTRB(20, 20, 20, 20), this.gap = 16});

  final List<Widget> children;
  final EdgeInsets padding;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    final ust = MediaQuery.paddingOf(context).top;
    return Container(
      width: double.infinity,
      padding: padding.copyWith(top: padding.top + ust),
      decoration: BoxDecoration(
        color: c.headerBg,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(c.headerRadius)),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: c.headerText),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) SizedBox(height: gap),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

/// Başlık bloğu içindeki büyük başlık + üst satır.
class HeaderTitle extends StatelessWidget {
  const HeaderTitle({super.key, required this.ust, required this.baslik, this.trailing});

  final String ust;
  final String baslik;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ust, style: TextStyle(fontSize: 14, color: c.headerMuted)),
              const SizedBox(height: 4),
              Text(baslik, style: NarText.display(34, color: c.headerText)),
            ],
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Başlıktaki kare "+" butonu (parlak nar kırmızısı).
class KareButon extends StatelessWidget {
  const KareButon({super.key, required this.icon, required this.etiket, required this.onTap});

  final IconData icon;
  final String etiket;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Semantics(
      button: true,
      label: etiket,
      child: Material(
        color: c.brightButton,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(width: 48, height: 48, child: Icon(icon, color: Colors.white, size: 24)),
        ),
      ),
    );
  }
}

/// Bordo blok içindeki arama kutusu.
class HeaderArama extends StatelessWidget {
  const HeaderArama({super.key, required this.ipucu, required this.onChanged});

  final String ipucu;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: c.headerRaised, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(Icons.search, size: 20, color: c.headerMuted),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              onChanged: onChanged,
              style: TextStyle(fontSize: 16, color: c.headerText),
              cursorColor: c.headerAccent,
              decoration: InputDecoration(
                hintText: ipucu,
                hintStyle: TextStyle(color: c.headerMuted),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class GeriSatiri extends StatelessWidget {
  const GeriSatiri({super.key, this.sag});

  final Widget? sag;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Row(
      children: [
        IconButton(
          tooltip: 'Geri',
          onPressed: () => Navigator.maybePop(context),
          icon: Icon(Icons.chevron_left, size: 28, color: c.headerText),
        ),
        const Spacer(),
        if (sag != null) sag!,
      ],
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.bas, {super.key, this.boyut = 40, this.zemin, this.yazi});

  final String bas;
  final double boyut;
  final Color? zemin, yazi;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Container(
      width: boyut,
      height: boyut,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: zemin ?? c.avatarBg, shape: BoxShape.circle),
      child: Text(
        bas,
        style: boyut > 56
            ? NarText.display(boyut * 0.36, color: yazi ?? c.avatarText)
            : TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: yazi ?? c.avatarText),
      ),
    );
  }
}

class Rozet extends StatelessWidget {
  const Rozet(this.metin, {super.key, required this.renk, required this.zemin, this.icon});

  final String metin;
  final Color renk, zemin;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: zemin, borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: renk), const SizedBox(width: 4)],
          Text(metin, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: renk)),
        ]),
      );
}

/// Gri zeminli parçalı seçici (Bugün / Tarih seç / Tüm geçmiş, tema seçimi).
class Parcali<T> extends StatelessWidget {
  const Parcali({super.key, required this.secenekler, required this.secili, required this.onSec});

  final Map<T, String> secenekler;
  final T secili;
  final ValueChanged<T> onSec;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: c.chip, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          for (final e in secenekler.entries)
            Expanded(
              child: Semantics(
                selected: e.key == secili,
                button: true,
                child: GestureDetector(
                  onTap: () => onSec(e.key),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: e.key == secili ? NarColors.bordo : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: e.key == secili && c.page == NarColors.bordo ? Border.all(color: c.headerLine) : null,
                    ),
                    child: Text(
                      e.value,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: e.key == secili ? FontWeight.w600 : FontWeight.w500,
                        color: e.key == secili ? NarColors.acikPembe : c.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class BolumBasligi extends StatelessWidget {
  const BolumBasligi(this.metin, {super.key});
  final String metin;

  @override
  Widget build(BuildContext context) => Text(
        trUpperSafe(metin),
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.6, color: context.nar.muted),
      );
}

String trUpperSafe(String s) => s.replaceAll('i', 'İ').replaceAll('ı', 'I').toUpperCase();

class BosDurum extends StatelessWidget {
  const BosDurum({super.key, required this.metin, this.hata = false, this.onTekrar, this.tekrarEtiket = 'Tekrar dene'});

  final String metin;
  final bool hata;
  final VoidCallback? onTekrar;
  final String tekrarEtiket;

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(hata ? Icons.wifi_off_rounded : Icons.inbox_outlined, size: 40, color: c.muted),
          const SizedBox(height: 12),
          Text(metin, textAlign: TextAlign.center, style: TextStyle(color: c.muted, fontSize: 15)),
          if (onTekrar != null) ...[
            const SizedBox(height: 12),
            TextButton(onPressed: onTekrar, child: Text(tekrarEtiket, style: TextStyle(color: c.accent, fontWeight: FontWeight.w600))),
          ],
        ]),
      ),
    );
  }
}

/// Ana ekranlar arası alt menü (bordo).
class NarNav extends StatelessWidget {
  const NarNav({super.key, required this.secili, required this.onSec});

  final int secili;
  final ValueChanged<int> onSec;

  static const _ogeler = [
    (Icons.menu_book_outlined, 'Dersler'),
    (Icons.group_outlined, 'Öğrenciler'),
    (Icons.settings_outlined, 'Ayarlar'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.nar;
    return Container(
      decoration: BoxDecoration(color: c.navBg, border: Border(top: BorderSide(color: c.navBorder))),
      padding: EdgeInsets.fromLTRB(8, 8, 8, 8 + MediaQuery.paddingOf(context).bottom),
      child: Row(
        children: [
          for (var i = 0; i < _ogeler.length; i++)
            Expanded(
              child: Semantics(
                selected: i == secili,
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onSec(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(_ogeler[i].$1, color: i == secili ? c.navActive : c.navIdle),
                      const SizedBox(height: 4),
                      Text(
                        _ogeler[i].$2,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: i == secili ? FontWeight.w600 : FontWeight.w500,
                          color: i == secili ? c.navActive : c.navIdle,
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Uygulamanın tamamında birlikte kullanılan durum rengi seti.
({Color renk, Color zemin, Color halka}) durumRengi(BuildContext context, String durum) {
  final c = context.nar;
  return switch (durum) {
    'ok' => (renk: c.ok, zemin: c.okBg, halka: c.okRing),
    'warn' => (renk: c.warn, zemin: c.warnBg, halka: c.warnRing),
    'err' => (renk: c.err, zemin: c.errBg, halka: c.errRing),
    _ => (renk: c.muted, zemin: c.chip, halka: NarColors.acikPembe),
  };
}
