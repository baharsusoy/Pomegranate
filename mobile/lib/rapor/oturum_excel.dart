import 'package:excel/excel.dart';

import '../db/yerel_db.dart' show OturumKaydi;
import '../models/models.dart';

/// Bir dersteki oturum sayısı (başta / ortada / sonda).
const oturumSayisi = 3;

/// Dersin oturum kayıtlarından Excel (.xlsx) dosyası üretir.
///
/// Sayfalar:
/// * **Özet** — satır öğrenci, sütun tarih; hücrede "kaç oturumda görüldü / 3". Sonda toplam ve yüzde.
/// * **Oturum 1 / 2 / 3** — satır öğrenci, sütun tarih; görüldüyse ✓ ve saati.
///
/// [ogrenciler]: derse kayıtlı öğrenciler (hiç görülmeyenler de satırda çıksın diye).
/// Kayıtlarda olup listede olmayan öğrenciler de eklenir.
List<int> oturumExceli({required Ders ders, required List<OturumKaydi> kayitlar, required List<Ogrenci> ogrenciler}) {
  final adlar = <String, String>{for (final o in ogrenciler) o.ogrenciNo: o.adSoyad};
  for (final k in kayitlar) {
    adlar.putIfAbsent(k.ogrenciNo, () => k.adSoyad);
  }
  final nolar = adlar.keys.toList()..sort((a, b) => _sirala(adlar[a]!).compareTo(_sirala(adlar[b]!)));
  final gunler = kayitlar.map((k) => k.gun).toSet().toList()..sort();

  // (öğrenci, gün, oturum) → kayıt
  final gorulme = <String, OturumKaydi>{for (final k in kayitlar) '${k.ogrenciNo}|${k.gun}|${k.oturum}': k};

  final excel = Excel.createExcel();
  const ozet = 'Özet';
  excel.rename(excel.getDefaultSheet() ?? 'Sheet1', ozet);

  final baslik = CellStyle(bold: true, backgroundColorHex: ExcelColor.fromHexString('#F6F1F1'));
  final orta = CellStyle(horizontalAlign: HorizontalAlign.Center);
  final tamOrta = CellStyle(horizontalAlign: HorizontalAlign.Center, backgroundColorHex: ExcelColor.fromHexString('#E3F2EA'));

  void basliklar(Sheet s, List<String> l) {
    s.appendRow(l.map<CellValue?>(TextCellValue.new).toList());
    for (var i = 0; i < l.length; i++) {
      s.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0)).cellStyle = baslik;
    }
    s.setColumnWidth(0, 14);
    s.setColumnWidth(1, 28);
    for (var i = 2; i < l.length; i++) {
      s.setColumnWidth(i, 12);
    }
  }

  final tarihBasliklari = gunler.map(_gosterim).toList();

  // Özet
  final so = excel[ozet];
  basliklar(so, ['No', 'Ad Soyad', ...tarihBasliklari, 'Toplam', '%']);
  for (var r = 0; r < nolar.length; r++) {
    final no = nolar[r];
    var toplam = 0;
    final hucreler = <CellValue?>[TextCellValue(no), TextCellValue(adlar[no]!)];
    final tamGun = <int>{}; // 3/3 olan tarih sütunları
    for (var gi = 0; gi < gunler.length; gi++) {
      final g = gunler[gi];
      var n = 0;
      for (var o = 1; o <= oturumSayisi; o++) {
        if (gorulme.containsKey('$no|$g|$o')) n++;
      }
      toplam += n;
      if (n == oturumSayisi) tamGun.add(gi + 2);
      hucreler.add(TextCellValue('$n/$oturumSayisi'));
    }
    final enFazla = gunler.length * oturumSayisi;
    hucreler
      ..add(TextCellValue('$toplam/$enFazla'))
      ..add(IntCellValue(enFazla == 0 ? 0 : (toplam * 100 / enFazla).round()));
    so.appendRow(hucreler);
    for (var c = 2; c < hucreler.length; c++) {
      so.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r + 1)).cellStyle = tamGun.contains(c) ? tamOrta : orta;
    }
  }

  // Oturum sayfaları
  for (var o = 1; o <= oturumSayisi; o++) {
    final s = excel['Oturum $o'];
    basliklar(s, ['No', 'Ad Soyad', ...tarihBasliklari, 'Toplam']);
    for (var r = 0; r < nolar.length; r++) {
      final no = nolar[r];
      var n = 0;
      final hucreler = <CellValue?>[TextCellValue(no), TextCellValue(adlar[no]!)];
      for (final g in gunler) {
        final k = gorulme['$no|$g|$o'];
        if (k != null) n++;
        hucreler.add(TextCellValue(k == null ? '' : '✓ ${_saat(k.zaman)}'));
      }
      hucreler.add(TextCellValue('$n/${gunler.length}'));
      s.appendRow(hucreler);
      for (var c = 2; c < hucreler.length; c++) {
        s.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r + 1)).cellStyle = orta;
      }
    }
  }

  excel.setDefaultSheet(ozet);
  return excel.encode() ?? (throw StateError('Excel dosyası oluşturulamadı'));
}

/// yyyy-MM-dd → dd.MM.yyyy
String _gosterim(String gun) {
  final p = gun.split('-');
  return p.length == 3 ? '${p[2]}.${p[1]}.${p[0]}' : gun;
}

String _saat(DateTime z) => '${z.hour.toString().padLeft(2, '0')}:${z.minute.toString().padLeft(2, '0')}';

/// Türkçe harfleri sıralamada doğru yere koymak için kaba bir anahtar.
String _sirala(String s) {
  const harita = {'ç': 'c{', 'ğ': 'g{', 'ı': 'h{', 'i': 'i', 'ö': 'o{', 'ş': 's{', 'ü': 'u{'};
  final k = s.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();
  return k.split('').map((c) => harita[c] ?? c).join();
}
