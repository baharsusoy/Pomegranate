/// En fazla [aralik]'ta bir izin veren basit sınır.
///
/// Gezici yoklamada iki yerde kullanılır:
/// * işlenen kare hızı (ör. saniyede 10 kare → 100 ms): telefon ısınmasın,
/// * onay sesi (300 ms): aynı anda birkaç kişi tanınınca tek ses çalsın.
class ZamanSiniri {
  ZamanSiniri(this.aralik, {this.tolerans = Duration.zero});

  final Duration aralik;

  /// Aralığın bu kadar eksiği de yeterli sayılır. Kamera kareleri tam aralıkla gelmez
  /// (30 kare/sn'de 3 kare = 99,99 ms): tolerans olmadan 100 ms sınırı her 4. kareyi alır, ~7,5 kare/sn.
  final Duration tolerans;
  DateTime? _son;

  /// [simdi] için izin varsa true döner ve zamanı kaydeder; yoksa false (kayıt değişmez).
  bool izinVer(DateTime simdi) {
    final son = _son;
    if (son != null && simdi.difference(son) < aralik - tolerans) return false;
    _son = simdi;
    return true;
  }

  /// Bir sonraki çağrıya hemen izin verilsin (ör. kamera yeniden açılınca).
  void sifirla() => _son = null;
}
