package com.pomegranate.service;

import com.pomegranate.dto.KayitliOgrenciDto;
import com.pomegranate.dto.OgrenciHafifDto;
import com.pomegranate.dto.TopluYoklamaKalemi;
import com.pomegranate.dto.YoklamaSatirDto;
import com.pomegranate.entity.*;
import com.pomegranate.exception.CakismaException;
import com.pomegranate.exception.GecersizIstekException;
import com.pomegranate.exception.KayitBulunamadiException;
import com.pomegranate.repository.*;
import com.pomegranate.security.AktifKullanici;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.*;
import java.util.function.Function;
import java.util.stream.Collectors;

@Service
@Transactional(readOnly = true)
public class YoklamaService {

    public static final ZoneId ISTANBUL_ZONE = ZoneId.of("Europe/Istanbul");
    public static final Duration SAAT_FARKI_TOLERANSI = Duration.ofMinutes(3);
    private static final DateTimeFormatter TR_TARIH_FMT = DateTimeFormatter.ofPattern("dd.MM.yyyy");

    private final OgrenciRepository ogrenciRepository;
    private final DersRepository dersRepository;
    private final YoklamaRepository yoklamaRepository;
    private final DersOgrenciRepository dersOgrenciRepository;
    private final YoklamaOturumuRepository yoklamaOturumuRepository;
    private final HocaRepository hocaRepository;
    private final YetkiServisi yetkiServisi;

    public YoklamaService(OgrenciRepository ogrenciRepository,
                          DersRepository dersRepository,
                          YoklamaRepository yoklamaRepository,
                          DersOgrenciRepository dersOgrenciRepository,
                          YoklamaOturumuRepository yoklamaOturumuRepository,
                          HocaRepository hocaRepository,
                          YetkiServisi yetkiServisi) {
        this.ogrenciRepository = ogrenciRepository;
        this.dersRepository = dersRepository;
        this.yoklamaRepository = yoklamaRepository;
        this.dersOgrenciRepository = dersOgrenciRepository;
        this.yoklamaOturumuRepository = yoklamaOturumuRepository;
        this.hocaRepository = hocaRepository;
        this.yetkiServisi = yetkiServisi;
    }

    public record CsvRaporSonucu(String dosyaAdi, byte[] icerik) {
    }

    // ==================== DERS İŞLEMLERİ (YETKİ VE SAHİPLİK KORUMALI) ====================

    @Transactional
    public Map<String, Object> dersEkle(String dersKodu, String dersAdi, Integer opsiyonelHocaId, boolean sahipsizBirak) {
        AktifKullanici ak = yetkiServisi.aktifKullanici();
        String temizKod = zorunluTemizle(dersKodu, "dersKodu");
        String temizAd = zorunluTemizle(dersAdi, "dersAdi");

        if (dersRepository.existsByDersKoduIgnoreCase(temizKod)) {
            throw new CakismaException("Bu ders koduna ait bir ders zaten var: " + temizKod);
        }

        Hoca atanacakHoca;
        if (ak.isAdmin()) {
            if (sahipsizBirak) {
                atanacakHoca = null;
            } else if (opsiyonelHocaId != null) {
                atanacakHoca = hocaRepository.findById(opsiyonelHocaId)
                        .orElseThrow(() -> new KayitBulunamadiException("Atanacak öğretmen bulunamadı (ID: " + opsiyonelHocaId + ")"));
            } else {
                atanacakHoca = hocaRepository.findById(ak.hocaId())
                        .orElseThrow(() -> new KayitBulunamadiException("Öğretmen hesabı bulunamadı."));
            }
        } else {
            atanacakHoca = hocaRepository.findById(ak.hocaId())
                    .orElseThrow(() -> new KayitBulunamadiException("Öğretmen hesabı bulunamadı."));
        }

        Ders yeniDers = new Ders();
        yeniDers.setDersKodu(temizKod);
        yeniDers.setDersAdi(temizAd);
        yeniDers.setHoca(atanacakHoca);
        Ders kaydedilen = dersRepository.save(yeniDers);

        return dersMapOlustur(kaydedilen, atanacakHoca);
    }

    /**
     * HOCA yalnızca kendi derslerini (hoca_id = token.hocaId) görür;
     * ADMIN tüm dersleri (sahipli ve sahipsiz) hocaId ve hocaAdSoyad bilgisiyle görür.
     */
    public List<Map<String, Object>> tumDersleriYetkiyeGoreGetir() {
        AktifKullanici ak = yetkiServisi.aktifKullanici();
        List<Ders> dersler = ak.isAdmin()
                ? dersRepository.findAllWithHocaOrderByDersIdAsc()
                : dersRepository.findByHocaIdWithHocaOrderByDersIdAsc(ak.hocaId());

        List<Map<String, Object>> sonuc = new ArrayList<>(dersler.size());
        for (Ders d : dersler) {
            sonuc.add(dersMapOlustur(d, d.getHoca()));
        }
        return sonuc;
    }

    /**
     * Giriş yapmış öğretmenin boşta (hoca_id IS NULL) bir dersi atomik olarak üzerine almasını sağlar.
     */
    @Transactional
    public Map<String, Object> dersSahiplen(Integer dersId) {
        if (dersId == null) {
            throw new GecersizIstekException("'dersId' boş olamaz.");
        }
        AktifKullanici ak = yetkiServisi.aktifKullanici();

        if (!dersRepository.existsById(dersId)) {
            throw new KayitBulunamadiException("Ders bulunamadı (ID: " + dersId + ")");
        }

        int etkilenen = dersRepository.dersiSahiplenAtomik(dersId, ak.hocaId());
        if (etkilenen == 0) {
            throw new CakismaException("Bu ders zaten bir öğretmene atanmış.");
        }

        Ders guncel = dersRepository.findByIdWithHoca(dersId)
                .orElseThrow(() -> new KayitBulunamadiException("Ders bulunamadı (ID: " + dersId + ")"));

        Map<String, Object> yanit = new LinkedHashMap<>();
        yanit.put("status", "success");
        yanit.put("message", "Ders başarıyla üzerinize alındı: " + guncel.getDersKodu());
        yanit.put("data", dersMapOlustur(guncel, guncel.getHoca()));
        return yanit;
    }

    @Transactional
    public Map<String, Object> dersSil(Integer dersId) {
        Ders ders = yetkiServisi.dersErisimKontrol(dersId);

        int silinenYoklama = yoklamaRepository.deleteByDersId(dersId);
        int silinenOturum = yoklamaOturumuRepository.deleteByDersId(dersId);
        int silinenDersOgrenci = dersOgrenciRepository.deleteByDersId(dersId);
        dersRepository.deleteByDersIdDirect(dersId);

        Map<String, Object> sonuc = new LinkedHashMap<>();
        sonuc.put("status", "success");
        sonuc.put("message", "Ders ve bağlı tüm kayıtlar başarıyla silindi: " + ders.getDersKodu());
        sonuc.put("silinenOturumSayisi", silinenOturum);
        sonuc.put("silinenYoklamaSayisi", silinenYoklama);
        sonuc.put("silinenKayitliOgrenciBaglantisi", silinenDersOgrenci);
        return sonuc;
    }

    // ==================== ÖĞRENCİ HAVUZU İŞLEMLERİ ====================

    @Transactional
    public Ogrenci ogrenciKaydet(String ogrenciNo, String adSoyad, String yuzVeri) {
        yetkiServisi.aktifKullanici();
        String temizNo = zorunluTemizle(ogrenciNo, "ogrenciNo");
        String temizAd = zorunluTemizle(adSoyad, "adSoyad");

        if (ogrenciRepository.existsByOgrenciNo(temizNo)) {
            throw new CakismaException("Bu numaraya ait bir öğrenci zaten sistemde var: " + temizNo);
        }

        Ogrenci yeniOgrenci = new Ogrenci();
        yeniOgrenci.setOgrenciNo(temizNo);
        yeniOgrenci.setOgrenciAdSoyad(temizAd);
        yeniOgrenci.setOgrenciYuzVeri(yuzVeri);

        return ogrenciRepository.save(yeniOgrenci);
    }

    public List<Ogrenci> tumOgrencileriGetir() {
        yetkiServisi.aktifKullanici();
        return ogrenciRepository.findAll();
    }

    public List<Map<String, Object>> tumOgrencileriHafifGetir() {
        yetkiServisi.aktifKullanici();
        List<OgrenciHafifDto> ogrenciler = ogrenciRepository.findAllHafif();
        List<Map<String, Object>> hafifListe = new ArrayList<>(ogrenciler.size());
        for (OgrenciHafifDto o : ogrenciler) {
            hafifListe.add(ogrenciHafifMap(o));
        }
        return hafifListe;
    }

    public Ogrenci ogrenciGetirByNo(String ogrenciNo) {
        yetkiServisi.aktifKullanici();
        String temizNo = zorunluTemizle(ogrenciNo, "ogrenciNo");
        return ogrenciRepository.findByOgrenciNo(temizNo)
                .orElseThrow(() -> new KayitBulunamadiException("Öğrenci bulunamadı: " + temizNo));
    }

    @Transactional
    public Ogrenci ogrenciGuncelle(String ogrenciNo, String yeniAdSoyad, String yeniYuzVeri) {
        Ogrenci ogrenci = ogrenciGetirByNo(ogrenciNo);
        if (yeniAdSoyad != null && !yeniAdSoyad.trim().isEmpty()) {
            ogrenci.setOgrenciAdSoyad(yeniAdSoyad.trim());
        }
        if (yeniYuzVeri != null && !yeniYuzVeri.trim().isEmpty()) {
            ogrenci.setOgrenciYuzVeri(yeniYuzVeri);
        }
        return ogrenciRepository.save(ogrenci);
    }

    /**
     * Öğrenci silme ortak havuzu etkilediği için yalnızca ADMIN yetkisine açıktır (HOCA -> 403).
     */
    @Transactional
    public void ogrenciSil(Integer ogrenciId) {
        yetkiServisi.adminZorunlu();
        if (ogrenciId == null || !ogrenciRepository.existsById(ogrenciId)) {
            throw new KayitBulunamadiException("Silinecek öğrenci bulunamadı (ID: " + ogrenciId + ")");
        }
        yoklamaRepository.deleteByOgrenciId(ogrenciId);
        dersOgrenciRepository.deleteByOgrenciId(ogrenciId);
        ogrenciRepository.deleteByOgrenciIdDirect(ogrenciId);
    }

    @Transactional
    public void ogrenciSilByNo(String ogrenciNo) {
        yetkiServisi.adminZorunlu();
        String temizNo = zorunluTemizle(ogrenciNo, "ogrenciNo");
        OgrenciHafifDto ogr = ogrenciRepository.findHafifByOgrenciNo(temizNo)
                .orElseThrow(() -> new KayitBulunamadiException("Silinecek öğrenci bulunamadı: " + temizNo));
        ogrenciSil(ogr.ogrenciId());
    }

    // ==================== DERSE ÖĞRENCİ ATAMA İŞLEMLERİ ====================

    @Transactional
    public Map<String, Object> derseOgrenciKaydet(Integer dersId, String ogrenciNo) {
        Ders ders = yetkiServisi.dersErisimKontrol(dersId);
        String temizNo = zorunluTemizle(ogrenciNo, "ogrenciNo");

        OgrenciHafifDto ogrHafif = ogrenciRepository.findHafifByOgrenciNo(temizNo)
                .orElseThrow(() -> new KayitBulunamadiException("Öğrenci bulunamadı: " + temizNo));

        if (dersOgrenciRepository.existsByDers_DersIdAndOgrenci_OgrenciId(dersId, ogrHafif.ogrenciId())) {
            throw new CakismaException("Öğrenci zaten bu derse kayıtlı: " + temizNo);
        }

        DersOgrenci kayit = new DersOgrenci();
        kayit.setDers(ders);
        kayit.setOgrenci(ogrenciRepository.getReferenceById(ogrHafif.ogrenciId()));
        kayit.setKayitTarihi(LocalDate.now(ISTANBUL_ZONE));
        DersOgrenci kaydedilen = dersOgrenciRepository.save(kayit);

        Map<String, Object> data = new LinkedHashMap<>();
        data.put("kayitId", kaydedilen.getKayitId());
        data.put("dersId", ders.getDersId());
        data.put("dersKodu", ders.getDersKodu());
        data.put("dersAdi", ders.getDersAdi());
        data.put("ogrenciId", ogrHafif.ogrenciId());
        data.put("ogrenciNo", ogrHafif.ogrenciNo());
        data.put("ogrenciAdSoyad", ogrHafif.ogrenciAdSoyad());
        data.put("adSoyad", ogrHafif.ogrenciAdSoyad());
        data.put("kayitTarihi", kaydedilen.getKayitTarihi().toString());
        return data;
    }

    @Transactional
    public Map<String, Object> derseTopluOgrenciKaydet(Integer dersId, List<String> ogrenciNoListesi, boolean tumOgrenciler) {
        Ders ders = yetkiServisi.dersErisimKontrol(dersId);

        List<OgrenciHafifDto> hedefOgrenciler;
        List<String> istekSirasi;

        if (tumOgrenciler) {
            hedefOgrenciler = ogrenciRepository.findAllHafif();
            istekSirasi = hedefOgrenciler.stream().map(OgrenciHafifDto::ogrenciNo).toList();
        } else {
            if (ogrenciNoListesi == null || ogrenciNoListesi.isEmpty()) {
                throw new GecersizIstekException("'ogrenciNoListesi' boş olamaz veya 'tumOgrenciler': true gönderilmelidir.");
            }
            istekSirasi = ogrenciNoListesi;
            hedefOgrenciler = ogrenciRepository.findAllHafifByOgrenciNoIn(new LinkedHashSet<>(ogrenciNoListesi));
        }

        Map<String, OgrenciHafifDto> noMap = hedefOgrenciler.stream()
                .collect(Collectors.toMap(OgrenciHafifDto::ogrenciNo, Function.identity(), (a, b) -> a));

        Set<Integer> mevcutKayitliIdler = new HashSet<>(dersOgrenciRepository.findKayitliOgrenciIdleri(dersId));
        LocalDate bugun = LocalDate.now(ISTANBUL_ZONE);

        int eklenen = 0;
        int zatenKayitli = 0;
        int bulunamayan = 0;
        List<Map<String, Object>> sonuclar = new ArrayList<>(istekSirasi.size());

        for (String hamNo : istekSirasi) {
            String no = hamNo == null ? "" : hamNo.trim();
            if (no.isEmpty()) {
                continue;
            }
            Map<String, Object> kalemSonuc = new LinkedHashMap<>();
            kalemSonuc.put("ogrenciNo", no);

            OgrenciHafifDto ogr = noMap.get(no);
            if (ogr == null) {
                bulunamayan++;
                kalemSonuc.put("durum", "not_found");
                kalemSonuc.put("mesaj", "Öğrenci sistemde bulunamadı.");
            } else if (mevcutKayitliIdler.contains(ogr.ogrenciId())) {
                zatenKayitli++;
                kalemSonuc.put("ogrenciId", ogr.ogrenciId());
                kalemSonuc.put("adSoyad", ogr.ogrenciAdSoyad());
                kalemSonuc.put("durum", "already_enrolled");
                kalemSonuc.put("mesaj", "Öğrenci zaten derse kayıtlı.");
            } else {
                DersOgrenci kayit = new DersOgrenci();
                kayit.setDers(ders);
                kayit.setOgrenci(ogrenciRepository.getReferenceById(ogr.ogrenciId()));
                kayit.setKayitTarihi(bugun);
                dersOgrenciRepository.save(kayit);

                mevcutKayitliIdler.add(ogr.ogrenciId());
                eklenen++;
                kalemSonuc.put("ogrenciId", ogr.ogrenciId());
                kalemSonuc.put("adSoyad", ogr.ogrenciAdSoyad());
                kalemSonuc.put("durum", "added");
                kalemSonuc.put("mesaj", "Derse kaydedildi.");
            }
            sonuclar.add(kalemSonuc);
        }

        Map<String, Object> yanit = new LinkedHashMap<>();
        yanit.put("status", "success");
        yanit.put("dersId", ders.getDersId());
        yanit.put("dersKodu", ders.getDersKodu());
        yanit.put("eklenenSayisi", eklenen);
        yanit.put("zatenKayitliSayisi", zatenKayitli);
        yanit.put("bulunamayanSayisi", bulunamayan);
        yanit.put("toplamKayitli", mevcutKayitliIdler.size());
        yanit.put("message", eklenen + " öğrenci derse eklendi.");
        yanit.put("sonuclar", sonuclar);
        return yanit;
    }

    @Transactional
    public void derstenOgrenciCikar(Integer dersId, String ogrenciNo) {
        yetkiServisi.dersErisimKontrol(dersId);
        String temizNo = zorunluTemizle(ogrenciNo, "ogrenciNo");

        OgrenciHafifDto ogr = ogrenciRepository.findHafifByOgrenciNo(temizNo)
                .orElseThrow(() -> new KayitBulunamadiException("Öğrenci bulunamadı: " + temizNo));

        int silinen = dersOgrenciRepository.deleteByDersIdAndOgrenciId(dersId, ogr.ogrenciId());
        if (silinen == 0) {
            throw new KayitBulunamadiException("Öğrenci bu derse kayıtlı değil: " + temizNo);
        }
    }

    public List<Map<String, Object>> derseKayitliOgrencileriGetir(Integer dersId) {
        yetkiServisi.dersErisimKontrol(dersId);
        List<KayitliOgrenciDto> kayitlar = dersOgrenciRepository.findKayitliOgrencilerHafif(dersId);
        List<Map<String, Object>> ogrenciListesi = new ArrayList<>(kayitlar.size());
        for (KayitliOgrenciDto k : kayitlar) {
            Map<String, Object> map = new LinkedHashMap<>();
            map.put("kayitId", k.kayitId());
            map.put("ogrenciId", k.ogrenciId());
            map.put("ogrenciNo", k.ogrenciNo());
            map.put("ogrenciAdSoyad", k.ogrenciAdSoyad());
            map.put("adSoyad", k.ogrenciAdSoyad());
            map.put("yuzKayitli", k.yuzKayitli());
            map.put("kayitTarihi", k.kayitTarihi().toString());
            ogrenciListesi.add(map);
        }
        return ogrenciListesi;
    }

    public List<Map<String, Object>> derseKayitsizOgrencileriGetir(Integer dersId) {
        yetkiServisi.dersErisimKontrol(dersId);
        List<OgrenciHafifDto> kayitsizlar = dersOgrenciRepository.findDerseKayitsizOgrencilerHafif(dersId);
        List<Map<String, Object>> sonuc = new ArrayList<>(kayitsizlar.size());
        for (OgrenciHafifDto o : kayitsizlar) {
            sonuc.add(ogrenciHafifMap(o));
        }
        return sonuc;
    }

    public List<Ogrenci> derseKayitliOgrencileriYuzVerisiyleGetir(Integer dersId, boolean bossaTumOgrenciler) {
        yetkiServisi.dersErisimKontrol(dersId);
        long kayitliSayisi = dersOgrenciRepository.countByDers_DersId(dersId);
        if (kayitliSayisi > 0) {
            return dersOgrenciRepository.findKayitliOgrencilerYuzVerisiyle(dersId);
        }
        if (bossaTumOgrenciler) {
            return ogrenciRepository.findAll();
        }
        return List.of();
    }

    /**
     * Öğrencinin kayıtlı olduğu dersleri döner (HOCA için yalnızca kendi dersleri, ADMIN için tümü).
     */
    public List<Map<String, Object>> ogrencininDersleriniGetir(String ogrenciNo) {
        AktifKullanici ak = yetkiServisi.aktifKullanici();
        String temizNo = zorunluTemizle(ogrenciNo, "ogrenciNo");
        OgrenciHafifDto ogr = ogrenciRepository.findHafifByOgrenciNo(temizNo)
                .orElseThrow(() -> new KayitBulunamadiException("Öğrenci bulunamadı: " + temizNo));

        List<Ders> dersler = ak.isAdmin()
                ? dersOgrenciRepository.findDerslerByOgrenciId(ogr.ogrenciId())
                : dersOgrenciRepository.findDerslerByOgrenciIdAndHocaId(ogr.ogrenciId(), ak.hocaId());

        List<Map<String, Object>> sonuc = new ArrayList<>(dersler.size());
        for (Ders d : dersler) {
            sonuc.add(dersMapOlustur(d, d.getHoca()));
        }
        return sonuc;
    }

    // ==================== OTURUM (SESSION) İŞLEMLERİ ====================

    @Transactional
    public Map<String, Object> oturumAc(Integer dersId, LocalDate tarih, String baslik, String aciklama) {
        Ders ders = yetkiServisi.dersErisimKontrol(dersId);

        Optional<YoklamaOturumu> mevcutAcik = yoklamaOturumuRepository.findByDersIdAndDurum(dersId, OturumDurumu.OPEN);
        if (mevcutAcik.isPresent()) {
            YoklamaOturumu acik = mevcutAcik.get();
            throw new CakismaException("Bu derste zaten açık bir yoklama oturumu bulunuyor (Oturum ID: "
                    + acik.getOturumId() + ", Tarih: " + acik.getTarih()
                    + "). Yeni oturum açmadan önce mevcut oturumu kapatın.");
        }

        LocalDate secilenTarih = (tarih != null) ? tarih : LocalDate.now(ISTANBUL_ZONE);
        OffsetDateTime simdi = OffsetDateTime.now(ISTANBUL_ZONE);

        YoklamaOturumu oturum = new YoklamaOturumu();
        oturum.setDers(ders);
        oturum.setTarih(secilenTarih);
        oturum.setBaslik(baslik != null && !baslik.trim().isEmpty() ? baslik.trim() : null);
        oturum.setAciklama(aciklama != null && !aciklama.trim().isEmpty() ? aciklama.trim() : null);
        oturum.setDurum(OturumDurumu.OPEN);
        oturum.setOlusturmaZamani(simdi);
        oturum.setKapanisZamani(null);

        YoklamaOturumu kaydedilen = yoklamaOturumuRepository.save(oturum);
        long toplamKayitli = dersOgrenciRepository.countByDers_DersId(dersId);
        return oturumMapOlustur(kaydedilen, 0L, toplamKayitli);
    }

    public List<Map<String, Object>> dersinOturumlariniGetir(Integer dersId) {
        yetkiServisi.dersErisimKontrol(dersId);
        List<YoklamaOturumu> oturumlar = yoklamaOturumuRepository.findByDersIdDesc(dersId);
        long toplamKayitli = dersOgrenciRepository.countByDers_DersId(dersId);

        Map<Integer, Long> katilimSayilari = new HashMap<>();
        for (Object[] satir : yoklamaRepository.countGroupByOturumForDers(dersId)) {
            katilimSayilari.put((Integer) satir[0], (Long) satir[1]);
        }

        List<Map<String, Object>> liste = new ArrayList<>(oturumlar.size());
        for (YoklamaOturumu o : oturumlar) {
            long katilan = katilimSayilari.getOrDefault(o.getOturumId(), 0L);
            liste.add(oturumMapOlustur(o, katilan, toplamKayitli));
        }
        return liste;
    }

    public Map<String, Object> oturumDetayGetir(Integer oturumId) {
        YoklamaOturumu oturum = yetkiServisi.oturumErisimKontrol(oturumId);
        long katilan = yoklamaRepository.countByOturum_OturumId(oturumId);
        long toplamKayitli = dersOgrenciRepository.countByDers_DersId(oturum.getDers().getDersId());
        return oturumMapOlustur(oturum, katilan, toplamKayitli);
    }

    @Transactional
    public Map<String, Object> oturumKapat(Integer oturumId) {
        YoklamaOturumu oturum = yetkiServisi.oturumErisimKontrol(oturumId);
        if (oturum.getDurum() == OturumDurumu.OPEN) {
            oturum.setDurum(OturumDurumu.CLOSED);
            oturum.setKapanisZamani(OffsetDateTime.now(ISTANBUL_ZONE));
            oturum = yoklamaOturumuRepository.save(oturum);
        }
        long katilan = yoklamaRepository.countByOturum_OturumId(oturumId);
        long toplamKayitli = dersOgrenciRepository.countByDers_DersId(oturum.getDers().getDersId());
        return oturumMapOlustur(oturum, katilan, toplamKayitli);
    }

    @Transactional
    public Map<String, Object> oturumYenidenAc(Integer oturumId) {
        YoklamaOturumu oturum = yetkiServisi.oturumErisimKontrol(oturumId);
        Integer dersId = oturum.getDers().getDersId();

        if (yoklamaOturumuRepository.existsByDers_DersIdAndDurumAndOturumIdNot(dersId, OturumDurumu.OPEN, oturumId)) {
            throw new CakismaException("Bu derste zaten başka bir açık yoklama oturumu bulunuyor. "
                    + "Bu oturumu yeniden açmak için önce mevcut açık oturumu kapatmalısınız.");
        }

        if (oturum.getDurum() == OturumDurumu.CLOSED) {
            oturum.setDurum(OturumDurumu.OPEN);
            oturum.setKapanisZamani(null);
            oturum = yoklamaOturumuRepository.save(oturum);
        }

        long katilan = yoklamaRepository.countByOturum_OturumId(oturumId);
        long toplamKayitli = dersOgrenciRepository.countByDers_DersId(dersId);
        return oturumMapOlustur(oturum, katilan, toplamKayitli);
    }

    @Transactional
    public Map<String, Object> oturumSil(Integer oturumId) {
        YoklamaOturumu oturum = yetkiServisi.oturumErisimKontrol(oturumId);
        int silinenYoklama = yoklamaRepository.deleteByOturumId(oturumId);
        yoklamaOturumuRepository.deleteByOturumIdDirect(oturumId);

        Map<String, Object> sonuc = new LinkedHashMap<>();
        sonuc.put("status", "success");
        sonuc.put("message", "Yoklama oturumu ve bağlı yoklama kayıtları silindi.");
        sonuc.put("oturumId", oturumId);
        sonuc.put("dersKodu", oturum.getDers().getDersKodu());
        sonuc.put("tarih", oturum.getTarih().toString());
        sonuc.put("silinenYoklamaSayisi", silinenYoklama);
        return sonuc;
    }

    // ==================== YOKLAMA İŞLEMLERİ (OTURUM + SAHİPLİK KORUMALI) ====================

    @Transactional
    public Map<String, Object> oturumaYoklamaAl(Integer oturumId,
                                                String ogrenciNo,
                                                OffsetDateTime istemciZamani,
                                                String kaynak) {
        YoklamaOturumu oturum = yetkiServisi.oturumErisimKontrol(oturumId);
        String temizNo = zorunluTemizle(ogrenciNo, "ogrenciNo");

        if (oturum.getDurum() == OturumDurumu.CLOSED) {
            if (istemciZamani == null) {
                throw new CakismaException("Bu yoklama oturumu kapatılmış. Zaman bilgisi olmadan kapalı oturuma yoklama eklenemez.");
            }
            OffsetDateTime kapanis = oturum.getKapanisZamani();
            if (kapanis != null && istemciZamani.isAfter(kapanis.plus(SAAT_FARKI_TOLERANSI))) {
                throw new CakismaException("Yoklama çekim zamanı oturumun kapanış zamanından sonra olduğu için reddedildi.");
            }
        }

        OgrenciHafifDto ogrenci = ogrenciRepository.findHafifByOgrenciNo(temizNo)
                .orElseThrow(() -> new KayitBulunamadiException("Öğrenci bulunamadı: " + temizNo));

        Integer dersId = oturum.getDers().getDersId();
        long dersKayitliSayisi = dersOgrenciRepository.countByDers_DersId(dersId);
        if (dersKayitliSayisi > 0
                && !dersOgrenciRepository.existsByDers_DersIdAndOgrenci_OgrenciId(dersId, ogrenci.ogrenciId())) {
            throw new CakismaException("Öğrenci bu derse kayıtlı değil: " + temizNo);
        }

        if (yoklamaRepository.existsByOturum_OturumIdAndOgrenci_OgrenciId(oturumId, ogrenci.ogrenciId())) {
            Map<String, Object> ignored = new LinkedHashMap<>();
            ignored.put("status", "ignored");
            ignored.put("message", "Öğrenci bu oturumda zaten yoklama verdi.");
            ignored.put("oturumId", oturumId);
            ignored.put("studentNo", ogrenci.ogrenciNo());
            ignored.put("studentName", ogrenci.ogrenciAdSoyad());
            return ignored;
        }

        OffsetDateTime kayitZamani = (istemciZamani != null) ? istemciZamani : OffsetDateTime.now(ISTANBUL_ZONE);

        Yoklama yeniYoklama = new Yoklama();
        yeniYoklama.setOturum(oturum);
        yeniYoklama.setDers(oturum.getDers());
        yeniYoklama.setOgrenci(ogrenciRepository.getReferenceById(ogrenci.ogrenciId()));
        yeniYoklama.setTarih(oturum.getTarih());
        yeniYoklama.setKayitZamani(kayitZamani);
        yeniYoklama.setKaynak(kaynak != null ? kaynak : "CANLI");
        Yoklama kaydedilen = yoklamaRepository.save(yeniYoklama);

        Map<String, Object> basarili = new LinkedHashMap<>();
        basarili.put("status", "success");
        basarili.put("message", "Yoklama başarıyla eklendi.");
        basarili.put("yoklamaId", kaydedilen.getYoklamaId());
        basarili.put("oturumId", oturumId);
        basarili.put("tarih", oturum.getTarih().toString());
        basarili.put("kayitZamani", formatZaman(kayitZamani));
        basarili.put("studentNo", ogrenci.ogrenciNo());
        basarili.put("studentName", ogrenci.ogrenciAdSoyad());
        return basarili;
    }

    @Transactional
    public Map<String, Object> oturumaTopluYoklamaAl(Integer oturumId, List<TopluYoklamaKalemi> kalemler) {
        YoklamaOturumu oturum = yetkiServisi.oturumErisimKontrol(oturumId);
        Integer dersId = oturum.getDers().getDersId();

        if (kalemler == null || kalemler.isEmpty()) {
            Map<String, Object> bos = new LinkedHashMap<>();
            bos.put("status", "success");
            bos.put("oturumId", oturumId);
            bos.put("dersId", dersId);
            bos.put("tarih", oturum.getTarih().toString());
            bos.put("eklenenSayisi", 0);
            bos.put("addedCount", 0);
            bos.put("zatenKayitliSayisi", 0);
            bos.put("derseKayitliDegilSayisi", 0);
            bos.put("bulunamayanSayisi", 0);
            bos.put("reddedilenZamanSayisi", 0);
            bos.put("message", "Gönderilen yoklama listesi boş.");
            bos.put("sonuclar", List.of());
            return bos;
        }

        boolean hicZamanYok = kalemler.stream().allMatch(k -> k.zaman() == null);
        if (oturum.getDurum() == OturumDurumu.CLOSED && hicZamanYok) {
            throw new CakismaException("Bu yoklama oturumu kapatılmış. Kapalı oturuma çevrimdışı toplu yoklama "
                    + "göndermek için her kaydın çekim zamanı ('zaman') gönderilmelidir.");
        }

        Set<String> benzersizNolar = kalemler.stream()
                .map(k -> k.ogrenciNo() == null ? "" : k.ogrenciNo().trim())
                .filter(s -> !s.isEmpty())
                .collect(Collectors.toCollection(LinkedHashSet::new));

        Map<String, OgrenciHafifDto> noMap = ogrenciRepository.findAllHafifByOgrenciNoIn(benzersizNolar).stream()
                .collect(Collectors.toMap(OgrenciHafifDto::ogrenciNo, Function.identity(), (a, b) -> a));

        Set<Integer> dersKayitliIdSet = dersOgrenciRepository.findKayitliOgrenciIdleri(dersId);
        boolean katiKayitKontrolu = !dersKayitliIdSet.isEmpty();

        Set<Integer> mevcutYoklamaIdSet = new HashSet<>(yoklamaRepository.findOgrenciIdleriByOturumId(oturumId));

        int eklenenSayisi = 0;
        int zatenKayitliSayisi = 0;
        int derseKayitliDegilSayisi = 0;
        int bulunamayanSayisi = 0;
        int reddedilenZamanSayisi = 0;
        List<Map<String, Object>> sonuclar = new ArrayList<>(kalemler.size());

        OffsetDateTime simdi = OffsetDateTime.now(ISTANBUL_ZONE);
        OffsetDateTime sonKabulZamani = oturum.getKapanisZamani() != null
                ? oturum.getKapanisZamani().plus(SAAT_FARKI_TOLERANSI)
                : null;

        for (TopluYoklamaKalemi kalem : kalemler) {
            String no = kalem.ogrenciNo() == null ? "" : kalem.ogrenciNo().trim();
            if (no.isEmpty()) {
                continue;
            }
            Map<String, Object> kSonuc = new LinkedHashMap<>();
            kSonuc.put("ogrenciNo", no);

            OgrenciHafifDto ogr = noMap.get(no);
            if (ogr == null) {
                bulunamayanSayisi++;
                kSonuc.put("durum", "not_found");
                kSonuc.put("mesaj", "Öğrenci bulunamadı.");
                sonuclar.add(kSonuc);
                continue;
            }

            kSonuc.put("ogrenciId", ogr.ogrenciId());
            kSonuc.put("adSoyad", ogr.ogrenciAdSoyad());

            if (oturum.getDurum() == OturumDurumu.CLOSED) {
                if (kalem.zaman() == null) {
                    reddedilenZamanSayisi++;
                    kSonuc.put("durum", "session_closed");
                    kSonuc.put("mesaj", "Kapalı oturuma zaman bilgisi olmadan kayıt eklenemez.");
                    sonuclar.add(kSonuc);
                    continue;
                }
                if (sonKabulZamani != null && kalem.zaman().isAfter(sonKabulZamani)) {
                    reddedilenZamanSayisi++;
                    kSonuc.put("durum", "session_closed");
                    kSonuc.put("mesaj", "Çekim zamanı oturum kapanış zamanından sonra.");
                    sonuclar.add(kSonuc);
                    continue;
                }
            }

            if (katiKayitKontrolu && !dersKayitliIdSet.contains(ogr.ogrenciId())) {
                derseKayitliDegilSayisi++;
                kSonuc.put("durum", "not_enrolled");
                kSonuc.put("mesaj", "Öğrenci bu derse kayıtlı değil.");
                sonuclar.add(kSonuc);
                continue;
            }

            if (mevcutYoklamaIdSet.contains(ogr.ogrenciId())) {
                zatenKayitliSayisi++;
                kSonuc.put("durum", "already_present");
                kSonuc.put("mesaj", "Öğrenci bu oturumda zaten kayıtlı.");
                sonuclar.add(kSonuc);
                continue;
            }

            OffsetDateTime kayitZamani = kalem.zaman() != null ? kalem.zaman() : simdi;
            Yoklama yeniYoklama = new Yoklama();
            yeniYoklama.setOturum(oturum);
            yeniYoklama.setDers(oturum.getDers());
            yeniYoklama.setOgrenci(ogrenciRepository.getReferenceById(ogr.ogrenciId()));
            yeniYoklama.setTarih(oturum.getTarih());
            yeniYoklama.setKayitZamani(kayitZamani);
            yeniYoklama.setKaynak("TOPLU");
            yoklamaRepository.save(yeniYoklama);

            mevcutYoklamaIdSet.add(ogr.ogrenciId());
            eklenenSayisi++;
            kSonuc.put("durum", "added");
            kSonuc.put("kayitZamani", formatZaman(kayitZamani));
            kSonuc.put("mesaj", "Yoklama eklendi.");
            sonuclar.add(kSonuc);
        }

        Map<String, Object> yanit = new LinkedHashMap<>();
        yanit.put("status", "success");
        yanit.put("oturumId", oturumId);
        yanit.put("dersId", dersId);
        yanit.put("tarih", oturum.getTarih().toString());
        yanit.put("eklenenSayisi", eklenenSayisi);
        yanit.put("addedCount", eklenenSayisi);
        yanit.put("zatenKayitliSayisi", zatenKayitliSayisi);
        yanit.put("derseKayitliDegilSayisi", derseKayitliDegilSayisi);
        yanit.put("bulunamayanSayisi", bulunamayanSayisi);
        yanit.put("reddedilenZamanSayisi", reddedilenZamanSayisi);
        yanit.put("message", eklenenSayisi + " öğrencinin yoklaması başarıyla eklendi.");
        yanit.put("sonuclar", sonuclar);
        return yanit;
    }

    @Transactional
    public Map<String, Object> dersIcinYoklamaAlDetayli(Integer dersId, String ogrenciNo, OffsetDateTime istemciZamani) {
        YoklamaOturumu oturum = acikOturumGetirVeyaOtomatikAc(dersId);
        return oturumaYoklamaAl(oturum.getOturumId(), ogrenciNo, istemciZamani, "CANLI");
    }

    @Transactional
    public Map<String, Object> dersIcinTopluYoklamaAlDetayli(Integer dersId, List<TopluYoklamaKalemi> kalemler) {
        YoklamaOturumu oturum = acikOturumGetirVeyaOtomatikAc(dersId);
        return oturumaTopluYoklamaAl(oturum.getOturumId(), kalemler);
    }

    // ==================== LİSTELEME VE SİLME ====================

    public List<Map<String, Object>> oturumYoklamasiniFormatliGetir(Integer oturumId) {
        yetkiServisi.oturumErisimKontrol(oturumId);
        return formatYoklamaSatirlari(yoklamaRepository.findSatirlarByOturumId(oturumId));
    }

    public List<Map<String, Object>> gununYoklamasiniFormatliGetir(Integer dersId) {
        return tariheGoreYoklamaFormatliGetir(dersId, LocalDate.now(ISTANBUL_ZONE));
    }

    public List<Map<String, Object>> tariheGoreYoklamaFormatliGetir(Integer dersId, LocalDate tarih) {
        yetkiServisi.dersErisimKontrol(dersId);
        LocalDate hedefTarih = (tarih != null) ? tarih : LocalDate.now(ISTANBUL_ZONE);
        return formatYoklamaSatirlari(yoklamaRepository.findSatirlarByDersIdAndTarih(dersId, hedefTarih));
    }

    public List<Map<String, Object>> dersinTumYoklamalariniFormatliGetir(Integer dersId) {
        yetkiServisi.dersErisimKontrol(dersId);
        return formatYoklamaSatirlari(yoklamaRepository.findSatirlarByDersId(dersId));
    }

    /**
     * Öğrencinin yoklama geçmişini döner: HOCA için yalnızca kendi derslerindeki kayıtlar, ADMIN için tümü.
     */
    public List<Map<String, Object>> ogrencininYoklamaGecmisiniFormatliGetir(String ogrenciNo) {
        AktifKullanici ak = yetkiServisi.aktifKullanici();
        String temizNo = zorunluTemizle(ogrenciNo, "ogrenciNo");
        OgrenciHafifDto ogr = ogrenciRepository.findHafifByOgrenciNo(temizNo)
                .orElseThrow(() -> new KayitBulunamadiException("Öğrenci bulunamadı: " + temizNo));

        List<YoklamaSatirDto> satirlar = ak.isAdmin()
                ? yoklamaRepository.findSatirlarByOgrenciId(ogr.ogrenciId())
                : yoklamaRepository.findSatirlarByOgrenciIdAndHocaId(ogr.ogrenciId(), ak.hocaId());
        return formatYoklamaSatirlari(satirlar);
    }

    @Transactional
    public void yoklamaSil(Integer yoklamaId) {
        yetkiServisi.yoklamaKaydiErisimKontrol(yoklamaId);
        yoklamaRepository.deleteByYoklamaIdDirect(yoklamaId);
    }

    // ==================== RAPORLAR, İSTATİSTİKLER VE CSV ====================

    public Map<String, Object> oturumDurumRaporuGetir(Integer oturumId) {
        YoklamaOturumu oturum = yetkiServisi.oturumErisimKontrol(oturumId);
        Ders ders = oturum.getDers();

        List<KayitliOgrenciDto> kayitliListesi = dersOgrenciRepository.findKayitliOgrencilerHafif(ders.getDersId());
        Set<Integer> kayitliIdSet = kayitliListesi.stream()
                .map(KayitliOgrenciDto::ogrenciId)
                .collect(Collectors.toSet());

        List<YoklamaSatirDto> oturumYoklamalari = yoklamaRepository.findSatirlarByOturumId(oturumId);

        Map<Integer, Map<String, Object>> gelenMap = new LinkedHashMap<>();
        int kayitDisiGelenSayisi = 0;
        for (YoklamaSatirDto y : oturumYoklamalari) {
            if (!gelenMap.containsKey(y.ogrenciId())) {
                boolean derseKayitli = kayitliIdSet.contains(y.ogrenciId());
                if (!derseKayitli) {
                    kayitDisiGelenSayisi++;
                }
                Map<String, Object> ogrMap = new LinkedHashMap<>();
                ogrMap.put("yoklamaId", y.yoklamaId());
                ogrMap.put("ogrenciId", y.ogrenciId());
                ogrMap.put("ogrenciNo", y.ogrenciNo());
                ogrMap.put("ogrenciAdSoyad", y.ogrenciAdSoyad());
                ogrMap.put("adSoyad", y.ogrenciAdSoyad());
                ogrMap.put("kayitZamani", formatZaman(y.kayitZamani()));
                ogrMap.put("kaynak", y.kaynak());
                ogrMap.put("derseKayitli", derseKayitli);
                gelenMap.put(y.ogrenciId(), ogrMap);
            }
        }

        List<Map<String, Object>> gelenler = new ArrayList<>(gelenMap.values());
        List<Map<String, Object>> gelmeyenler = new ArrayList<>();
        for (KayitliOgrenciDto k : kayitliListesi) {
            if (!gelenMap.containsKey(k.ogrenciId())) {
                Map<String, Object> ogrMap = new LinkedHashMap<>();
                ogrMap.put("ogrenciId", k.ogrenciId());
                ogrMap.put("ogrenciNo", k.ogrenciNo());
                ogrMap.put("ogrenciAdSoyad", k.ogrenciAdSoyad());
                ogrMap.put("adSoyad", k.ogrenciAdSoyad());
                ogrMap.put("derseKayitli", true);
                gelmeyenler.add(ogrMap);
            }
        }

        int toplamKayitli = kayitliListesi.size();
        int gelenSayisi = gelenler.size();
        int gelmeyenSayisi = gelmeyenler.size();

        Map<String, Object> rapor = new LinkedHashMap<>();
        rapor.put("oturumId", oturum.getOturumId());
        rapor.put("oturumBaslik", oturum.getBaslik());
        rapor.put("durum", oturum.getDurum().name());
        rapor.put("aktifMi", oturum.isAktifMi());
        rapor.put("olusturmaZamani", formatZaman(oturum.getOlusturmaZamani()));
        rapor.put("kapanisZamani", formatZaman(oturum.getKapanisZamani()));
        rapor.put("dersId", ders.getDersId());
        rapor.put("dersKodu", ders.getDersKodu());
        rapor.put("dersAdi", ders.getDersAdi());
        rapor.put("tarih", oturum.getTarih().toString());
        rapor.put("toplamKayitli", toplamKayitli);
        rapor.put("gelenSayisi", gelenSayisi);
        rapor.put("gelmeyenSayisi", gelmeyenSayisi);
        rapor.put("kayitDisiGelenSayisi", kayitDisiGelenSayisi);
        rapor.put("ozetMetni", gelenSayisi + " Var / " + gelmeyenSayisi + " Yok");
        rapor.put("gelenler", gelenler);
        rapor.put("gelmeyenler", gelmeyenler);
        return rapor;
    }

    public Map<String, Object> yoklamaDurumRaporuGetir(Integer dersId, LocalDate tarih) {
        Ders ders = yetkiServisi.dersErisimKontrol(dersId);
        LocalDate sorguTarihi = (tarih != null) ? tarih : LocalDate.now(ISTANBUL_ZONE);

        List<KayitliOgrenciDto> kayitliListesi = dersOgrenciRepository.findKayitliOgrencilerHafif(dersId);
        Set<Integer> kayitliIdSet = kayitliListesi.stream()
                .map(KayitliOgrenciDto::ogrenciId)
                .collect(Collectors.toSet());

        List<YoklamaOturumu> gununOturumlari = yoklamaOturumuRepository.findByDersIdAndTarihAsc(dersId, sorguTarihi);
        List<YoklamaSatirDto> gununYoklamalari = yoklamaRepository.findSatirlarByDersIdAndTarih(dersId, sorguTarihi);

        Map<Integer, Integer> oturumBazindaSayac = new HashMap<>();
        Map<Integer, List<YoklamaSatirDto>> ogrenciyeGoreYoklamalar = new LinkedHashMap<>();
        for (YoklamaSatirDto y : gununYoklamalari) {
            oturumBazindaSayac.merge(y.oturumId(), 1, Integer::sum);
            ogrenciyeGoreYoklamalar.computeIfAbsent(y.ogrenciId(), k -> new ArrayList<>()).add(y);
        }

        List<Map<String, Object>> gelenler = new ArrayList<>();
        int kayitDisiGelenSayisi = 0;
        for (Map.Entry<Integer, List<YoklamaSatirDto>> entry : ogrenciyeGoreYoklamalar.entrySet()) {
            YoklamaSatirDto ilk = entry.getValue().get(0);
            boolean derseKayitli = kayitliIdSet.contains(ilk.ogrenciId());
            if (!derseKayitli) {
                kayitDisiGelenSayisi++;
            }
            Map<String, Object> ogrMap = new LinkedHashMap<>();
            ogrMap.put("ogrenciId", ilk.ogrenciId());
            ogrMap.put("ogrenciNo", ilk.ogrenciNo());
            ogrMap.put("ogrenciAdSoyad", ilk.ogrenciAdSoyad());
            ogrMap.put("adSoyad", ilk.ogrenciAdSoyad());
            ogrMap.put("katildigiOturumSayisi", entry.getValue().size());
            ogrMap.put("derseKayitli", derseKayitli);
            gelenler.add(ogrMap);
        }

        List<Map<String, Object>> gelmeyenler = new ArrayList<>();
        for (KayitliOgrenciDto k : kayitliListesi) {
            if (!ogrenciyeGoreYoklamalar.containsKey(k.ogrenciId())) {
                Map<String, Object> ogrMap = new LinkedHashMap<>();
                ogrMap.put("ogrenciId", k.ogrenciId());
                ogrMap.put("ogrenciNo", k.ogrenciNo());
                ogrMap.put("ogrenciAdSoyad", k.ogrenciAdSoyad());
                ogrMap.put("adSoyad", k.ogrenciAdSoyad());
                ogrMap.put("derseKayitli", true);
                gelmeyenler.add(ogrMap);
            }
        }

        List<Map<String, Object>> oturumOzetleri = new ArrayList<>(gununOturumlari.size());
        for (YoklamaOturumu o : gununOturumlari) {
            long katilan = oturumBazindaSayac.getOrDefault(o.getOturumId(), 0);
            oturumOzetleri.add(oturumMapOlustur(o, katilan, kayitliListesi.size()));
        }

        int toplamKayitli = kayitliListesi.size();
        int gelenSayisi = gelenler.size();
        int gelmeyenSayisi = gelmeyenler.size();

        Map<String, Object> rapor = new LinkedHashMap<>();
        rapor.put("dersId", ders.getDersId());
        rapor.put("dersKodu", ders.getDersKodu());
        rapor.put("dersAdi", ders.getDersAdi());
        rapor.put("tarih", sorguTarihi.toString());
        rapor.put("oturumSayisi", gununOturumlari.size());
        rapor.put("toplamKayitli", toplamKayitli);
        rapor.put("gelenSayisi", gelenSayisi);
        rapor.put("gelmeyenSayisi", gelmeyenSayisi);
        rapor.put("kayitDisiGelenSayisi", kayitDisiGelenSayisi);
        rapor.put("ozetMetni", gelenSayisi + " Var / " + gelmeyenSayisi + " Yok");
        rapor.put("oturumlar", oturumOzetleri);
        rapor.put("gelenler", gelenler);
        rapor.put("gelmeyenler", gelmeyenler);
        return rapor;
    }

    public Map<String, Object> dersIstatistikleriGetir(Integer dersId) {
        Ders ders = yetkiServisi.dersErisimKontrol(dersId);
        List<YoklamaOturumu> oturumlar = yoklamaOturumuRepository.findByDersIdAsc(dersId);
        List<KayitliOgrenciDto> kayitliListesi = dersOgrenciRepository.findKayitliOgrencilerHafif(dersId);
        List<YoklamaSatirDto> tumYoklamalar = yoklamaRepository.findSatirlarByDersId(dersId);

        int toplamOturum = oturumlar.size();
        long acikOturumSayisi = oturumlar.stream().filter(YoklamaOturumu::isAktifMi).count();

        Map<Integer, Long> oturumKatilimMap = new HashMap<>();
        Map<Integer, Set<Integer>> ogrenciOturumSetMap = new HashMap<>();
        Map<Integer, String[]> ogrenciBilgiMap = new LinkedHashMap<>();
        Set<Integer> kayitliIdSet = new HashSet<>();

        for (KayitliOgrenciDto k : kayitliListesi) {
            kayitliIdSet.add(k.ogrenciId());
            ogrenciBilgiMap.put(k.ogrenciId(), new String[]{k.ogrenciNo(), k.ogrenciAdSoyad()});
            ogrenciOturumSetMap.put(k.ogrenciId(), new HashSet<>());
        }

        for (YoklamaSatirDto y : tumYoklamalar) {
            oturumKatilimMap.merge(y.oturumId(), 1L, Long::sum);
            ogrenciBilgiMap.putIfAbsent(y.ogrenciId(), new String[]{y.ogrenciNo(), y.ogrenciAdSoyad()});
            ogrenciOturumSetMap.computeIfAbsent(y.ogrenciId(), k -> new HashSet<>()).add(y.oturumId());
        }

        List<Map<String, Object>> oturumOzetListesi = new ArrayList<>(oturumlar.size());
        for (YoklamaOturumu o : oturumlar) {
            long katilan = oturumKatilimMap.getOrDefault(o.getOturumId(), 0L);
            oturumOzetListesi.add(oturumMapOlustur(o, katilan, kayitliListesi.size()));
        }

        List<Map<String, Object>> ogrenciIstatistikleri = new ArrayList<>(ogrenciBilgiMap.size());
        double yuzdeToplami = 0.0;
        for (Map.Entry<Integer, String[]> e : ogrenciBilgiMap.entrySet()) {
            Integer ogrId = e.getKey();
            String ogrNo = e.getValue()[0];
            String adSoyad = e.getValue()[1];
            int katildigi = ogrenciOturumSetMap.getOrDefault(ogrId, Set.of()).size();
            int katilmadigi = Math.max(0, toplamOturum - katildigi);
            int devamYuzdesi = toplamOturum == 0 ? 0 : (int) Math.round(katildigi * 100.0 / toplamOturum);
            yuzdeToplami += devamYuzdesi;

            Map<String, Object> s = new LinkedHashMap<>();
            s.put("ogrenciId", ogrId);
            s.put("ogrenciNo", ogrNo);
            s.put("ogrenciAdSoyad", adSoyad);
            s.put("adSoyad", adSoyad);
            s.put("derseKayitli", kayitliIdSet.contains(ogrId));
            s.put("katildigiOturumSayisi", katildigi);
            s.put("katilmadigiOturumSayisi", katilmadigi);
            s.put("toplamOturumSayisi", toplamOturum);
            s.put("devamYuzdesi", devamYuzdesi);
            ogrenciIstatistikleri.add(s);
        }

        ogrenciIstatistikleri.sort(Comparator
                .comparingInt((Map<String, Object> m) -> (Integer) m.get("katildigiOturumSayisi"))
                .thenComparing(m -> (String) m.get("adSoyad")));

        int ortalamaKatilim = toplamOturum == 0 ? 0 : (int) Math.round((double) tumYoklamalar.size() / toplamOturum);
        int ortalamaDevamYuzdesi = (ogrenciIstatistikleri.isEmpty() || toplamOturum == 0)
                ? 0
                : (int) Math.round(yuzdeToplami / ogrenciIstatistikleri.size());

        Map<String, Object> sonuc = new LinkedHashMap<>();
        sonuc.put("dersId", ders.getDersId());
        sonuc.put("dersKodu", ders.getDersKodu());
        sonuc.put("dersAdi", ders.getDersAdi());
        sonuc.put("toplamKayitliOgrenci", kayitliListesi.size());
        sonuc.put("toplamOturumSayisi", toplamOturum);
        sonuc.put("acikOturumSayisi", acikOturumSayisi);
        sonuc.put("kapaliOturumSayisi", toplamOturum - acikOturumSayisi);
        sonuc.put("toplamYoklamaKaydi", tumYoklamalar.size());
        sonuc.put("ortalamaKatilim", ortalamaKatilim);
        sonuc.put("ortalamaDevamYuzdesi", ortalamaDevamYuzdesi);
        sonuc.put("oturumlar", oturumOzetListesi);
        sonuc.put("ogrenciler", ogrenciIstatistikleri);
        return sonuc;
    }

    public CsvRaporSonucu dersRaporCsvOlustur(Integer dersId) {
        Ders ders = yetkiServisi.dersErisimKontrol(dersId);
        List<YoklamaOturumu> oturumlar = yoklamaOturumuRepository.findByDersIdAsc(dersId);
        List<KayitliOgrenciDto> kayitliListesi = dersOgrenciRepository.findKayitliOgrencilerHafif(dersId);
        List<YoklamaSatirDto> tumYoklamalar = yoklamaRepository.findSatirlarByDersId(dersId);

        int toplamOturum = oturumlar.size();
        Set<Integer> kayitliIdSet = new HashSet<>();
        Map<Integer, String[]> ogrenciBilgiMap = new LinkedHashMap<>();
        Map<Integer, Set<Integer>> ogrenciOturumSetMap = new HashMap<>();

        for (KayitliOgrenciDto k : kayitliListesi) {
            kayitliIdSet.add(k.ogrenciId());
            ogrenciBilgiMap.put(k.ogrenciId(), new String[]{k.ogrenciNo(), k.ogrenciAdSoyad()});
            ogrenciOturumSetMap.put(k.ogrenciId(), new HashSet<>());
        }
        for (YoklamaSatirDto y : tumYoklamalar) {
            ogrenciBilgiMap.putIfAbsent(y.ogrenciId(), new String[]{y.ogrenciNo(), y.ogrenciAdSoyad()});
            ogrenciOturumSetMap.computeIfAbsent(y.ogrenciId(), k -> new HashSet<>()).add(y.oturumId());
        }

        List<Integer> siraliOgrenciIdler = new ArrayList<>(ogrenciBilgiMap.keySet());
        siraliOgrenciIdler.sort(Comparator
                .comparingInt((Integer id) -> ogrenciOturumSetMap.getOrDefault(id, Set.of()).size())
                .thenComparing(id -> ogrenciBilgiMap.get(id)[1]));

        StringBuilder sb = new StringBuilder();
        sb.append('\uFEFF');

        List<String> basliklar = new ArrayList<>();
        basliklar.add("Öğrenci No");
        basliklar.add("Ad Soyad");
        basliklar.add("Derse Kayıtlı");
        basliklar.add("Katıldığı Oturum");
        basliklar.add("Toplam Oturum");
        basliklar.add("Devam %");
        for (YoklamaOturumu o : oturumlar) {
            String etiket = o.getTarih().format(TR_TARIH_FMT) + " (#" + o.getOturumId()
                    + (o.getBaslik() != null && !o.getBaslik().isBlank() ? " " + o.getBaslik() : "") + ")";
            basliklar.add(etiket);
        }
        sb.append(basliklar.stream().map(this::csvHucre).collect(Collectors.joining(";"))).append("\r\n");

        for (Integer ogrId : siraliOgrenciIdler) {
            String[] bilgi = ogrenciBilgiMap.get(ogrId);
            Set<Integer> katildigiSet = ogrenciOturumSetMap.getOrDefault(ogrId, Set.of());
            int katildigi = katildigiSet.size();
            int yuzde = toplamOturum == 0 ? 0 : (int) Math.round(katildigi * 100.0 / toplamOturum);

            List<String> hucreler = new ArrayList<>();
            hucreler.add(bilgi[0]);
            hucreler.add(bilgi[1]);
            hucreler.add(kayitliIdSet.contains(ogrId) ? "EVET" : "KAYIT DIŞI");
            hucreler.add(String.valueOf(katildigi));
            hucreler.add(String.valueOf(toplamOturum));
            hucreler.add(String.valueOf(yuzde));
            for (YoklamaOturumu o : oturumlar) {
                hucreler.add(katildigiSet.contains(o.getOturumId()) ? "VAR" : "YOK");
            }
            sb.append(hucreler.stream().map(this::csvHucre).collect(Collectors.joining(";"))).append("\r\n");
        }

        String guvenliKod = ders.getDersKodu().replaceAll("[^A-Za-z0-9_-]", "");
        if (guvenliKod.isEmpty()) {
            guvenliKod = "ders_" + ders.getDersId();
        }
        String dosyaAdi = "yoklama_" + guvenliKod + "_" + LocalDate.now(ISTANBUL_ZONE) + ".csv";
        return new CsvRaporSonucu(dosyaAdi, sb.toString().getBytes(StandardCharsets.UTF_8));
    }

    // ==================== YARDIMCI METOTLAR ====================

    private YoklamaOturumu acikOturumGetirVeyaOtomatikAc(Integer dersId) {
        Ders ders = yetkiServisi.dersErisimKontrol(dersId);
        Optional<YoklamaOturumu> mevcutAcik = yoklamaOturumuRepository.findByDersIdAndDurum(dersId, OturumDurumu.OPEN);
        if (mevcutAcik.isPresent()) {
            return mevcutAcik.get();
        }

        YoklamaOturumu otomatik = new YoklamaOturumu();
        otomatik.setDers(ders);
        otomatik.setTarih(LocalDate.now(ISTANBUL_ZONE));
        otomatik.setBaslik("Otomatik Oturum");
        otomatik.setAciklama("Eski yoklama uç noktasından otomatik açıldı.");
        otomatik.setDurum(OturumDurumu.OPEN);
        otomatik.setOlusturmaZamani(OffsetDateTime.now(ISTANBUL_ZONE));
        otomatik.setKapanisZamani(null);
        return yoklamaOturumuRepository.save(otomatik);
    }

    private Map<String, Object> dersMapOlustur(Ders d, Hoca hoca) {
        Map<String, Object> map = new LinkedHashMap<>();
        map.put("dersId", d.getDersId());
        map.put("dersKodu", d.getDersKodu());
        map.put("dersAdi", d.getDersAdi());
        map.put("hocaId", hoca != null ? hoca.getHocaId() : null);
        map.put("hocaAdSoyad", hoca != null ? hoca.getAdSoyad() : null);
        map.put("hocaKullaniciAdi", hoca != null ? hoca.getKullaniciAdi() : null);
        map.put("sahipsizMi", hoca == null);
        return map;
    }

    private Map<String, Object> oturumMapOlustur(YoklamaOturumu o, long katilanSayisi, long toplamKayitli) {
        Ders ders = o.getDers();
        Map<String, Object> map = new LinkedHashMap<>();
        map.put("oturumId", o.getOturumId());
        map.put("dersId", ders.getDersId());
        map.put("dersKodu", ders.getDersKodu());
        map.put("dersAdi", ders.getDersAdi());
        map.put("tarih", o.getTarih().toString());
        map.put("baslik", o.getBaslik());
        map.put("aciklama", o.getAciklama());
        map.put("durum", o.getDurum().name());
        map.put("aktifMi", o.isAktifMi());
        map.put("olusturmaZamani", formatZaman(o.getOlusturmaZamani()));
        map.put("kapanisZamani", formatZaman(o.getKapanisZamani()));
        map.put("katilanSayisi", katilanSayisi);
        map.put("toplamKayitli", toplamKayitli);
        return map;
    }

    private Map<String, Object> ogrenciHafifMap(OgrenciHafifDto o) {
        Map<String, Object> map = new LinkedHashMap<>();
        map.put("ogrenciId", o.ogrenciId());
        map.put("ogrenciNo", o.ogrenciNo());
        map.put("ogrenciAdSoyad", o.ogrenciAdSoyad());
        map.put("adSoyad", o.ogrenciAdSoyad());
        map.put("yuzKayitli", o.yuzKayitli());
        return map;
    }

    private List<Map<String, Object>> formatYoklamaSatirlari(List<YoklamaSatirDto> satirlar) {
        List<Map<String, Object>> temizListe = new ArrayList<>(satirlar.size());
        for (YoklamaSatirDto y : satirlar) {
            Map<String, Object> kayit = new LinkedHashMap<>();
            kayit.put("yoklamaId", y.yoklamaId());
            kayit.put("ogrenciId", y.ogrenciId());
            kayit.put("ogrenciNo", y.ogrenciNo());
            kayit.put("adSoyad", y.ogrenciAdSoyad());
            kayit.put("ogrenciAdSoyad", y.ogrenciAdSoyad());
            kayit.put("dersId", y.dersId());
            kayit.put("dersKodu", y.dersKodu());
            kayit.put("dersAdi", y.dersAdi());
            kayit.put("tarih", y.tarih().toString());
            kayit.put("oturumId", y.oturumId());
            kayit.put("oturumBaslik", y.oturumBaslik());
            kayit.put("oturumDurum", y.oturumDurum().name());
            kayit.put("kayitZamani", formatZaman(y.kayitZamani()));
            kayit.put("kaynak", y.kaynak());
            temizListe.add(kayit);
        }
        return temizListe;
    }

    private String formatZaman(OffsetDateTime odt) {
        if (odt == null) {
            return null;
        }
        return odt.atZoneSameInstant(ISTANBUL_ZONE).toOffsetDateTime().toString();
    }

    private String zorunluTemizle(String deger, String alanAdi) {
        if (deger == null || deger.trim().isEmpty()) {
            throw new GecersizIstekException("'" + alanAdi + "' alanı zorunludur ve boş bırakılamaz.");
        }
        return deger.trim();
    }

    private String csvHucre(String s) {
        if (s == null) {
            return "";
        }
        if (s.contains(";") || s.contains("\"") || s.contains("\n") || s.contains("\r")) {
            return "\"" + s.replace("\"", "\"\"") + "\"";
        }
        return s;
    }
}
