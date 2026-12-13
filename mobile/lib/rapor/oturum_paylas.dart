import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../kuyruk.dart';
import '../models/models.dart';
import '../widgets/nar_widgets.dart';
import 'oturum_excel.dart';

/// Dersin oturum kayıtlarını (yalnızca bu telefonda tutulur) Excel dosyası yapıp paylaşma
/// menüsünü açar; hoca dosyanın nereye gideceğini (WhatsApp, Drive, e-posta…) orada seçer.
/// Kayıt yoksa bilgi gösterip false döner.
Future<bool> oturumExceliniPaylas(BuildContext context, Ders ders) async {
  try {
    final kuyruk = YoklamaKuyrugu.instance;
    final kayitlar = await kuyruk.oturumKayitlari(ders.dersId);
    if (kayitlar.isEmpty) {
      if (context.mounted) bilgiGoster(context, 'Bu derste bu telefonda henüz oturum kaydı yok');
      return false;
    }
    final kayitli = await kuyruk.dersOgrencileri(ders.dersId);
    final bytes = oturumExceli(ders: ders, kayitlar: kayitlar, ogrenciler: kayitli);
    final dir = await getTemporaryDirectory();
    final kod = ders.dersKodu.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '');
    final f = File('${dir.path}/oturumlar_${kod}_${isoTarih(DateTime.now())}.xlsx');
    await f.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(ShareParams(
      files: [XFile(f.path, mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')],
      subject: '${ders.dersKodu} · ${ders.dersAdi} oturum yoklaması',
      text: '${ders.dersKodu} oturum yoklaması (Pomegranate)',
    ));
    return true;
  } catch (e) {
    if (context.mounted) hataGoster(context, 'Excel oluşturulamadı: $e');
    return false;
  }
}
