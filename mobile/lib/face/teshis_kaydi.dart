import 'gezici_tanima.dart';

/// Gezici yoklamada eşik ölçmek için teşhis kaydı (CSV, `;` ayraçlı, ondalık nokta).
///
/// Her deneme bir "oy" satırı (ya da kare bulanıksa "bulanik"); bir iz kesinleşince, hoca elle
/// onaylayınca ya da doğrulamada kilidi açılınca bir olay satırı yazılır. Aynı izin oyları, o izin
/// son "kesin"/"elle" satırındaki öğrenciyle karşılaştırılarak aynı kişinin skorları ile en yakın
/// başka kişinin skorları ayrılabilir. Yalnızca bellekte ve telefonda tutulur; sunucuya gitmez.
class TeshisKaydi {
  TeshisKaydi({DateTime Function()? saat, this.enFazlaSatir = 50000}) : _saat = saat ?? DateTime.now;

  static const baslik = 'zaman;tur;iz;ogrenci;skor;ikinci_skor;fark;yuz_genisligi;keskinlik;dogrulama;durum';

  final DateTime Function() _saat;

  /// Bellek dolmasın: bu kadar satırdan sonra yeni satır yazılmaz.
  final int enFazlaSatir;

  final StringBuffer _b = StringBuffer();
  int _satir = 0;

  int get satirSayisi => _satir;
  bool get dolu => _satir >= enFazlaSatir;

  static String _s(double? d) => d == null ? '' : d.toStringAsFixed(4);

  void _yaz(List<Object?> alanlar) {
    if (dolu) return;
    _b.writeln(
        [_saat().toIso8601String(), ...alanlar.map((a) => a is double ? _s(a) : (a ?? '').toString())].join(';'));
    _satir++;
  }

  /// Model çalıştı, oy eklendi. [dogrulama]: iz kilitliyken alınan doğrulama oyu.
  void oy(Iz iz, Oy oy, {required bool dogrulama}) => _yaz([
        'oy',
        iz.id,
        oy.ogrenciNo,
        oy.skor,
        oy.ikinciSkor,
        oy.fark,
        iz.hamKutu.width.round(),
        iz.sonKeskinlik,
        dogrulama ? 1 : 0,
        iz.gorunen.name,
      ]);

  /// Kare bulanık olduğu için model çalışmadı.
  void bulanik(Iz iz, double keskinlik) => _yaz([
        'bulanik',
        iz.id,
        null,
        null,
        null,
        null,
        iz.hamKutu.width.round(),
        keskinlik,
        iz.kilitli ? 1 : 0,
        iz.gorunen.name
      ]);

  /// "kesin", "elle" ya da "kilit_acildi".
  void olay(String tur, Iz iz, String? ogrenciNo) =>
      _yaz([tur, iz.id, ogrenciNo, null, null, null, iz.hamKutu.width.round(), iz.sonKeskinlik, null, iz.gorunen.name]);

  /// Excel'in Türkçe ayarlarında da açılsın diye UTF-8 BOM ile.
  String get csv => '\uFEFF$baslik\n$_b';
}
