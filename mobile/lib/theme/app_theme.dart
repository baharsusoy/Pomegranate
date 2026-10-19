import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Nar renk paleti. Tasarımdaki iki tema:
///  * [NarColors.hibrit]  — beyaz zemin, öne çıkan yüzeyler (başlık, alt menü,
///    kamera, vurgulu kartlar) bordo. VARSAYILAN tema.
///  * [NarColors.koyu]    — "Nar · Koyu": aynı düzen, bordo zemin.
///
/// Ekranlar renkleri doğrudan değil, bu extension üzerinden okur:
/// `final c = context.nar;`
@immutable
class NarColors extends ThemeExtension<NarColors> {
  const NarColors({
    required this.page,
    required this.text,
    required this.muted,
    required this.line,
    required this.card,
    required this.chip,
    required this.accent,
    required this.danger,
    required this.dangerBorder,
    required this.headerBg,
    required this.headerText,
    required this.headerMuted,
    required this.headerRaised,
    required this.headerLine,
    required this.headerRadius,
    required this.headerAccent,
    required this.brightButton,
    required this.navBg,
    required this.navActive,
    required this.navIdle,
    required this.navBorder,
    required this.avatarBg,
    required this.avatarText,
    required this.ok,
    required this.okBg,
    required this.okRing,
    required this.warn,
    required this.warnBg,
    required this.warnRing,
    required this.err,
    required this.errBg,
    required this.errRing,
    required this.sheetBg,
    required this.cameraBg,
    required this.cameraShape,
  });

  // Gövde (beyaz kısım)
  final Color page, text, muted, line, card, chip, accent, danger, dangerBorder;
  // Bordo başlık bloğu
  final Color headerBg, headerText, headerMuted, headerRaised, headerLine, headerAccent;
  final double headerRadius;
  final Color brightButton;
  // Alt menü
  final Color navBg, navActive, navIdle, navBorder;
  // Baş harf dairesi
  final Color avatarBg, avatarText;
  // Durumlar
  final Color ok, okBg, okRing, warn, warnBg, warnRing, err, errBg, errRing;
  // Kiosk
  final Color sheetBg, cameraBg, cameraShape;

  static const bordo = Color(0xFF2A0E15);
  static const bordoRaised = Color(0xFF3A1720);
  static const narKirmizi = Color(0xFFA3122E);
  static const parlakNar = Color(0xFFD9304D);
  static const pembe = Color(0xFFFF9AAA);
  static const gulKurusu = Color(0xFFD4AEB6);
  static const acikPembe = Color(0xFFFBEFF1);

  static const hibrit = NarColors(
    page: Color(0xFFFFFFFF),
    text: Color(0xFF241417),
    muted: Color(0xFF6B5A5D),
    line: Color(0xFFF0E7E8),
    card: Color(0xFFFFFFFF),
    chip: Color(0xFFF6F1F1),
    accent: narKirmizi,
    danger: narKirmizi,
    dangerBorder: Color(0xFFE7C3CA),
    headerBg: bordo,
    headerText: acikPembe,
    headerMuted: gulKurusu,
    headerRaised: bordoRaised,
    headerLine: Color(0xFF5A2A37),
    headerAccent: pembe,
    headerRadius: 28,
    brightButton: parlakNar,
    navBg: bordo,
    navActive: pembe,
    navIdle: gulKurusu,
    navBorder: bordo,
    avatarBg: bordo,
    avatarText: pembe,
    ok: Color(0xFF1E6B47),
    okBg: Color(0xFFE3F2EA),
    okRing: Color(0xFF3FBF7F),
    warn: Color(0xFF6E4700),
    warnBg: Color(0xFFFFF3D6),
    warnRing: Color(0xFFF2B33D),
    err: narKirmizi,
    errBg: Color(0xFFFBE9EC),
    errRing: Color(0xFFFF5A72),
    sheetBg: Color(0xFFFFFFFF),
    cameraBg: bordoRaised,
    cameraShape: Color(0xFF4D2330),
  );

  static const koyu = NarColors(
    page: bordo,
    text: acikPembe,
    muted: gulKurusu,
    line: Color(0xFF4A1E29),
    card: Color(0xFF331219),
    chip: Color(0xFF331219),
    accent: pembe,
    danger: pembe,
    dangerBorder: Color(0xFF5A2A37),
    // Koyu temada başlık zeminle aynı renkte, blok görünmez (Nar düzeni).
    headerBg: bordo,
    headerText: acikPembe,
    headerMuted: gulKurusu,
    headerRaised: Color(0xFF3A1720),
    headerLine: Color(0xFF5A2A37),
    headerAccent: pembe,
    headerRadius: 0,
    brightButton: parlakNar,
    navBg: bordo,
    navActive: pembe,
    navIdle: gulKurusu,
    navBorder: Color(0xFF4A1E29),
    avatarBg: Color(0xFF5A2232),
    avatarText: acikPembe,
    ok: Color(0xFF5FD39B),
    okBg: Color(0xFF17382A),
    okRing: Color(0xFF5FD39B),
    warn: Color(0xFFF2B33D),
    warnBg: Color(0xFF45300F),
    warnRing: Color(0xFFF2B33D),
    err: Color(0xFFFF7A8E),
    errBg: Color(0xFF4A1622),
    errRing: Color(0xFFFF7A8E),
    sheetBg: Color(0xFF3A1720),
    cameraBg: Color(0xFF3A1720),
    cameraShape: Color(0xFF4D2330),
  );

  @override
  NarColors copyWith() => this;

  @override
  NarColors lerp(ThemeExtension<NarColors>? other, double t) {
    if (other is! NarColors) return this;
    return t < 0.5 ? this : other;
  }
}

extension NarContext on BuildContext {
  NarColors get nar => Theme.of(this).extension<NarColors>() ?? NarColors.hibrit;
}

/// Yazı tipleri: başlık Bricolage Grotesque, gövde Figtree, numara/kod IBM Plex Mono.
class NarText {
  static TextStyle display(double size, {Color? color, FontWeight weight = FontWeight.w700}) =>
      GoogleFonts.bricolageGrotesque(fontSize: size, fontWeight: weight, color: color, letterSpacing: -0.4, height: 1.1);

  static TextStyle mono(double size, {Color? color}) =>
      GoogleFonts.ibmPlexMono(fontSize: size, fontWeight: FontWeight.w500, color: color);
}

ThemeData buildTheme(NarColors c, Brightness b) {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: GoogleFonts.figtree().fontFamily,
    brightness: b,
    colorScheme: ColorScheme.fromSeed(
      seedColor: NarColors.narKirmizi,
      brightness: b,
      primary: b == Brightness.light ? NarColors.narKirmizi : NarColors.parlakNar,
      surface: c.page,
    ),
    scaffoldBackgroundColor: c.page,
    extensions: [c],
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: c.text, displayColor: c.text),
    dividerColor: c.line,
    snackBarTheme: SnackBarThemeData(
      backgroundColor: NarColors.bordo,
      contentTextStyle: GoogleFonts.figtree(color: NarColors.acikPembe, fontSize: 14),
      behavior: SnackBarBehavior.floating,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: b == Brightness.dark,
      fillColor: c.card,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.headerLine)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: b == Brightness.light ? const Color(0xFFD8C9CB) : c.headerLine),
      ),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c.accent, width: 2)),
    ),
    sliderTheme: SliderThemeData(activeTrackColor: c.accent, thumbColor: c.accent, inactiveTrackColor: c.line),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? c.accent : Colors.transparent),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: c.sheetBg, showDragHandle: true),
  );
}

final hibritTheme = buildTheme(NarColors.hibrit, Brightness.light);
final narKoyuTheme = buildTheme(NarColors.koyu, Brightness.dark);
