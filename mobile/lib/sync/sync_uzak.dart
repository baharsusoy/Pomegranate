import '../api/api_client.dart';
import '../db/yerel_db.dart';
import '../models/models.dart';

/// Gönderimin sonucu.
class GonderimSonucu {
  int gonderilen = 0, reddedilen = 0, ertelenen = 0;

  /// Kullanıcıya gösterilecek notlar (ör. "BSM301 sunucuda vardı, ona bağlandı").
  final List<String> uyarilar = [];

  /// Yarıda bağlantı koptu: kalanlar bir sonraki senkronda denenir.
  bool baglantiKoptu = false;

  /// Sunucu 401 döndürdü: token geçersiz, tekrar giriş gerekir. Kalanlar bekler.
  bool yetkisiz = false;
}

class CekimSonucu {
  int dersSayisi = 0, ogrenciSayisi = 0;
  final List<String> uyarilar = [];
}

enum _Durum { tamam, red, ertele }

class _Sonuc {
  const _Sonuc(this.durum, [this.mesaj]);
  final _Durum durum;
  final String? mesaj;
  static const tamam = _Sonuc(_Durum.tamam);
  static const ertele = _Sonuc(_Durum.ertele);
}

/// Bağlı kaydın (ders / öğrenci / oturum) sunucudaki id'si bilinmiyor.
class _Cozulemedi implements Exception {}

/// Telefon ↔ sunucu senkronu. Sunucu tarafında yalnızca mevcut uç noktalar kullanılır.
///
/// **Gönderim** ([gonder]): `bekleyen_islemler` sırayla gönderilir (ders → öğrenci → derse kayıt →
/// oturum aç → yoklama → oturum kapat… telefonda yapıldıkları sırayla). Her adım tekrar
/// denendiğinde güvenlidir:
/// * Ders ekle 409 → aynı kodlu ders hocanın dersleri arasında varsa ona bağlanır; boştaysa
///   üzerine alınır (`/claim`); başka hocanınsa reddedilir.
/// * Öğrenci kayıt 409 → sunucudaki öğrenci esas alınır (yüz verisi değiştirilmez).
/// * Oturum aç 409 → açık oturumun açıklamasındaki işaret bizimse (cevap kaybolmuş) ona bağlanır;
///   önceki günden kalmışsa kapatılıp yeniden denenir; aynı gün başka bir oturumsa o ders bekletilir.
/// * Toplu yoklamada `already_present` başarı sayılır.
///
/// Bağlantı koparsa durur; 401'de durur (token); 403/404/400'de o işlem reddedilir; beklenmeyen
/// hatada (5xx, 409) o dersin/öğrencinin sonraki işlemleri bekletilir, sıra bozulmaz.
///
/// **Çekim** ([cek]): sunucudaki hoca, ders, öğrenci ve her dersin kayıtlı öğrencileri, oturumları,
/// yoklamaları telefona yazılır; gönderilmemiş yerel değişiklikler korunur.
class Senkron {
  Senkron(this.api, this.db);
  final ApiClient api;
  final YerelDb db;

  // =====================================================================================
  //  GÖNDERİM
  // =====================================================================================

  Future<GonderimSonucu> gonder() async {
    final s = GonderimSonucu();
    final islemler = await db.islemler();
    final bekletilen = <String>{};
    final reddedilenAnahtar = <String, String>{};
    final islenen = <int>{};

    for (var i = 0; i < islemler.length; i++) {
      final op = islemler[i];
      if (islenen.contains(op.islemId)) continue;
      final anahtarlar = _anahtarlar(op);

      final red = anahtarlar.map((a) => reddedilenAnahtar[a]).whereType<String>().firstOrNull;
      if (red != null) {
        await db.islemReddet(op, red);
        s.reddedilen++;
        islenen.add(op.islemId);
        continue;
      }
      if (anahtarlar.any(bekletilen.contains)) {
        s.ertelenen++;
        continue;
      }

      // Aynı oturumun art arda gelen yoklamaları tek istekte gider.
      final grup = [op];
      if (op.tur == 'yoklama') {
        for (var j = i + 1; j < islemler.length; j++) {
          final o = islemler[j];
          if (islenen.contains(o.islemId)) continue;
          if (o.tur == 'yoklama' && o.veri['oturumId'] == op.veri['oturumId']) {
            grup.add(o);
          } else if (o.dersId == op.dersId) {
            break; // aynı derste başka bir işlem: sıra bozulmasın
          }
        }
      }
      islenen.addAll(grup.map((g) => g.islemId));

      Map<int, _Sonuc> sonuc;
      try {
        sonuc = await _isle(grup, s);
      } on ApiException catch (e) {
        if (e.baglanti) {
          s.baglantiKoptu = true;
          break;
        }
        if (e.yetkisiz) {
          s.yetkisiz = true;
          break;
        }
        final kalici = e.yasak || e.bulunamadi || e.durumKodu == 400;
        sonuc = {for (final g in grup) g.islemId: kalici ? _Sonuc(_Durum.red, e.message) : _Sonuc.ertele};
      } on _Cozulemedi {
        sonuc = {for (final g in grup) g.islemId: const _Sonuc(_Durum.red, 'Bağlı kayıt sunucuya gönderilemedi')};
      }

      for (final g in grup) {
        final r = sonuc[g.islemId] ?? _Sonuc.ertele;
        switch (r.durum) {
          case _Durum.tamam:
            await db.islemTamam(g.islemId);
            s.gonderilen++;
          case _Durum.red:
            final mesaj = r.mesaj ?? 'Sunucu reddetti';
            await db.islemReddet(g, mesaj);
            s.reddedilen++;
            final olusturma = _olusturmaAnahtari(g);
            if (olusturma != null) reddedilenAnahtar[olusturma] = 'Bağlı kayıt reddedildi: $mesaj';
          case _Durum.ertele:
            bekletilen.addAll(_anahtarlar(g));
            s.ertelenen++;
            if (r.mesaj != null) s.uyarilar.add(r.mesaj!);
        }
      }
    }
    return s;
  }

  /// Sırayı belirleyen anahtarlar: aynı ders / öğrenci / oturum.
  static Set<String> _anahtarlar(BekleyenIslem op) => {
        if (op.dersId != null) 'd:${op.dersId}',
        if (op.ogrenciNo != null) 'o:${op.ogrenciNo}',
        if (op.veri['oturumId'] != null) 's:${op.veri['oturumId']}',
      };

  /// Bu işlem bir kayıt oluşturuyorsa (reddedilirse ona bağlı işlemler de reddedilir) anahtarı.
  static String? _olusturmaAnahtari(BekleyenIslem op) => switch (op.tur) {
        'ders_ekle' => 'd:${op.dersId}',
        'ogrenci_kayit' => 'o:${op.ogrenciNo}',
        'oturum_ac' => 's:${op.veri['oturumId']}',
        _ => null,
      };

  Future<int> _coz(String tablo, Object? id) async {
    if (id is! num) throw _Cozulemedi();
    final s = await db.sunucuId(tablo, id.toInt());
    if (s == null) throw _Cozulemedi();
    return s;
  }

  Future<Map<int, _Sonuc>> _isle(List<BekleyenIslem> grup, GonderimSonucu s) async {
    final op = grup.first;
    final v = op.veri;
    final tek = op.islemId;
    switch (op.tur) {
      case 'ders_ekle':
        return {tek: await _dersEkle(op, s)};

      case 'ogrenci_kayit':
        final yerel = (v['ogrenciId'] as num).toInt();
        final no = v['ogrenciNo'] as String;
        Ogrenci o;
        try {
          o = await api.ogrenciKaydet(no, v['adSoyad'] as String, v['yuzVeri'] as String?);
        } on ApiException catch (e) {
          if (!e.cakisma) rethrow;
          o = await api.ogrenci(no);
          s.uyarilar.add('$no numaralı öğrenci sunucuda zaten kayıtlıydı; sunucudaki kullanıldı (yüz verisi değiştirilmedi)');
        }
        await db.idDegistir('ogrenciler', yerel, o.ogrenciId);
        return {tek: _Sonuc.tamam};

      case 'ogrenci_guncelle':
        await api.ogrenciGuncelle(v['ogrenciNo'] as String, adSoyad: v['adSoyad'] as String?, yuzVeri: v['yuzVeri'] as String?);
        return {tek: _Sonuc.tamam};

      case 'ders_ogrenci_ekle':
        final d = await _coz('dersler', v['dersId']);
        try {
          await api.derseOgrenciEkle(d, v['ogrenciNo'] as String);
        } on ApiException catch (e) {
          if (!e.cakisma) rethrow; // zaten kayıtlı
        }
        return {tek: _Sonuc.tamam};

      case 'ders_ogrenci_cikar':
        final d = await _coz('dersler', v['dersId']);
        try {
          await api.derstenOgrenciCikar(d, v['ogrenciNo'] as String);
        } on ApiException catch (e) {
          if (!e.bulunamadi) rethrow; // zaten kayıtlı değil
        }
        return {tek: _Sonuc.tamam};

      case 'oturum_ac':
        return {tek: await _oturumAc(op, s)};

      case 'oturum_kapat':
        final id = await _coz('yoklama_oturumlari', v['oturumId']);
        try {
          await api.oturumKapat(id);
        } on ApiException catch (e) {
          if (!e.bulunamadi) rethrow; // oturum sunucuda silinmiş: kapatılacak bir şey yok
        }
        return {tek: _Sonuc.tamam};

      case 'oturum_yeniden_ac':
        final id = await _coz('yoklama_oturumlari', v['oturumId']);
        try {
          await api.oturumYenidenAc(id);
        } on ApiException catch (e) {
          if (!e.cakisma) rethrow;
          final d = await _coz('dersler', v['dersId']);
          final acik = await api.aktifOturum(d);
          if (acik?.oturumId == id) return {tek: _Sonuc.tamam};
          return {tek: const _Sonuc(_Durum.ertele, 'Sunucuda bu derste başka bir açık oturum var; kapatılınca gönderilecek')};
        }
        return {tek: _Sonuc.tamam};

      case 'yoklama':
        final oturumId = await _coz('yoklama_oturumlari', v['oturumId']);
        final sonuc = await api.oturumaTopluYoklama(oturumId, [
          for (final g in grup) (g.veri['ogrenciNo'] as String, DateTime.parse(g.veri['zaman'] as String)),
        ]);
        return {
          for (final g in grup)
            g.islemId: switch (sonuc[g.veri['ogrenciNo']]) {
              ('added' || 'already_present', _) => _Sonuc.tamam,
              (final String d, final String m) when d.isNotEmpty => _Sonuc(_Durum.red, m.isEmpty ? d : m),
              _ => _Sonuc.ertele, // sonuç yok: kayıp olmasın, sonra denenir
            },
        };

      case 'yoklama_sil':
        final id = (v['yoklamaId'] as num?)?.toInt() ?? 0;
        var hedef = id > 0 ? id : null;
        if (hedef == null) {
          final oturumId = await _coz('yoklama_oturumlari', v['oturumId']);
          final l = await api.oturumYoklamasi(oturumId);
          hedef = l.where((k) => k.ogrenciNo == v['ogrenciNo']).firstOrNull?.yoklamaId;
          if (hedef == null) return {tek: _Sonuc.tamam}; // sunucuda zaten yok
        }
        try {
          await api.yoklamaSil(hedef);
        } on ApiException catch (e) {
          if (!e.bulunamadi) rethrow;
        }
        return {tek: _Sonuc.tamam};
    }
    return {tek: _Sonuc(_Durum.red, 'Bilinmeyen işlem: ${op.tur}')};
  }

  Future<_Sonuc> _dersEkle(BekleyenIslem op, GonderimSonucu s) async {
    final v = op.veri;
    final yerel = (v['dersId'] as num).toInt();
    final kod = v['dersKodu'] as String;
    final ad = v['dersAdi'] as String;
    bool ayni(Ders d) => d.dersKodu.toLowerCase() == kod.toLowerCase();
    try {
      final d = await api.dersEkle(kod, ad);
      await db.idDegistir('dersler', yerel, d.dersId);
      return _Sonuc.tamam;
    } on ApiException catch (e) {
      if (!e.cakisma) rethrow;
    }
    // Kod sunucuda var. Hocanın kendi dersiyse (ya da cevap kaybolmuşsa) ona bağlan.
    final benim = (await api.dersler()).where(ayni).firstOrNull;
    if (benim != null) {
      await db.idDegistir('dersler', yerel, benim.dersId);
      s.uyarilar.add('$kod sunucuda zaten vardı; telefondaki ders ona bağlandı');
      return _Sonuc.tamam;
    }
    // Boştaysa üzerine al.
    final bosta = (await api.bostaDersler()).where(ayni).firstOrNull;
    if (bosta != null) {
      try {
        final d = await api.dersSahiplen(bosta.dersId);
        await db.idDegistir('dersler', yerel, d.dersId);
        s.uyarilar.add('$kod sunucuda boştaydı; üzerinize alındı ve telefondaki ders ona bağlandı');
        return _Sonuc.tamam;
      } on ApiException catch (e) {
        if (!e.cakisma) rethrow; // bu arada başkası almış
      }
    }
    return _Sonuc(_Durum.red, 'Bu ders kodu başka bir öğretmene ait: $kod');
  }

  Future<_Sonuc> _oturumAc(BekleyenIslem op, GonderimSonucu s) async {
    final v = op.veri;
    final yerel = (v['oturumId'] as num).toInt();
    final dersId = await _coz('dersler', v['dersId']);
    final tarih = v['tarih'] as String;
    final isaret = v['aciklama'] as String?;
    for (var deneme = 0; deneme < 2; deneme++) {
      try {
        final o = await api.oturumAc(dersId, tarih, baslik: v['baslik'] as String?, aciklama: isaret);
        await db.idDegistir('yoklama_oturumlari', yerel, o.oturumId);
        return _Sonuc.tamam;
      } on ApiException catch (e) {
        if (!e.cakisma) rethrow;
      }
      final acik = await api.aktifOturum(dersId);
      if (acik == null) continue; // bu arada kapanmış: tekrar dene
      if (isaret != null && acik.aciklama == isaret) {
        // Önceki denemede açılmış, cevabı gelmemiş.
        await db.idDegistir('yoklama_oturumlari', yerel, acik.oturumId);
        return _Sonuc.tamam;
      }
      if (acik.tarih.compareTo(tarih) < 0) {
        await api.oturumKapat(acik.oturumId); // önceki günden açık kalmış: kayıtlar silinmez
        continue;
      }
      return const _Sonuc(_Durum.ertele, 'Sunucuda bu derste başka bir açık oturum var; kapatılınca gönderilecek');
    }
    return _Sonuc.ertele;
  }

  // =====================================================================================
  //  ÇEKİM
  // =====================================================================================

  Future<CekimSonucu> cek() async {
    final s = CekimSonucu();
    final ben = await api.ben();
    final dersler = await api.dersler();
    final ogrenciler = await api.ogrenciler();

    final hocalar = <int, Hoca>{ben.hocaId: ben};
    for (final d in dersler) {
      final id = d.hocaId;
      if (id == null || hocalar.containsKey(id) || d.hocaKullaniciAdi == null) continue;
      hocalar[id] = Hoca(hocaId: id, adSoyad: d.hocaAdSoyad ?? d.hocaKullaniciAdi!, kullaniciAdi: d.hocaKullaniciAdi!);
    }
    await db.hocalariYaz(hocalar.values.toList());

    for (final kod in await db.dersleriYaz(dersler)) {
      s.uyarilar.add('$kod sunucuda vardı; telefondaki ders ona bağlandı');
    }
    for (final no in await db.ogrencileriYaz(ogrenciler)) {
      s.uyarilar.add('$no numaralı öğrenci sunucuda vardı; sunucudaki kullanıldı');
    }
    for (final d in dersler) {
      final kayitli = await api.dersOgrencileri(d.dersId);
      final oturumlar = await api.oturumlar(d.dersId);
      final yoklama = await api.dersGecmisi(d.dersId);
      await db.dersVerisiniYaz(d.dersId, kayitli, oturumlar, yoklama);
    }
    s.dersSayisi = dersler.length;
    s.ogrenciSayisi = ogrenciler.length;
    return s;
  }
}
