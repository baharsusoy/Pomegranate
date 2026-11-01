package com.pomegranate.service;

import com.pomegranate.entity.Ders;
import com.pomegranate.entity.DersOgrenci;
import com.pomegranate.entity.Ogrenci;
import com.pomegranate.entity.Yoklama;
import com.pomegranate.repository.DersOgrenciRepository;
import com.pomegranate.repository.DersRepository;
import com.pomegranate.repository.OgrenciRepository;
import com.pomegranate.repository.YoklamaRepository;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.util.*;
import java.util.stream.Collectors;

@Service
public class YoklamaService {

    private final OgrenciRepository ogrenciRepository;
    private final DersRepository dersRepository;
    private final YoklamaRepository yoklamaRepository;
    private final DersOgrenciRepository dersOgrenciRepository;

    public YoklamaService(OgrenciRepository ogrenciRepository,
                          DersRepository dersRepository,
                          YoklamaRepository yoklamaRepository,
                          DersOgrenciRepository dersOgrenciRepository) {
        this.ogrenciRepository = ogrenciRepository;
        this.dersRepository = dersRepository;
        this.yoklamaRepository = yoklamaRepository;
        this.dersOgrenciRepository = dersOgrenciRepository;
    }

    // ==================== DERS İŞLEMLERİ ====================

    public Ders dersEkle(String dersKodu, String dersAdi) {
        Optional<Ders> mevcut = dersRepository.findByDersKodu(dersKodu);
        if (mevcut.isPresent()) {
            throw new RuntimeException("Bu ders koduna ait bir ders zaten var: " + dersKodu);
        }
        Ders yeniDers = new Ders();
        yeniDers.setDersKodu(dersKodu);
        yeniDers.setDersAdi(dersAdi);
        return dersRepository.save(yeniDers);
    }

    public List<Ders> tumDersleriGetir() {
        return dersRepository.findAll();
    }

    @Transactional
    public void dersSil(Integer dersId) {
        Ders ders = dersRepository.findById(dersId)
                .orElseThrow(() -> new RuntimeException("Silinecek ders bulunamadı!"));
        yoklamaRepository.deleteByDers(ders);
        dersOgrenciRepository.deleteByDers(ders);
        dersRepository.delete(ders);
    }

    // ==================== ÖĞRENCİ İŞLEMLERİ ====================

    public Ogrenci ogrenciKaydet(String ogrenciNo, String adSoyad, String yuzVeri) {
        Optional<Ogrenci> mevcutOgrenci = ogrenciRepository.findByOgrenciNo(ogrenciNo);
        if (mevcutOgrenci.isPresent()) {
            throw new RuntimeException("Bu numaraya ait bir öğrenci zaten sistemde var!");
        }

        Ogrenci yeniOgrenci = new Ogrenci();
        yeniOgrenci.setOgrenciNo(ogrenciNo);
        yeniOgrenci.setOgrenciAdSoyad(adSoyad);
        yeniOgrenci.setOgrenciYuzVeri(yuzVeri);

        return ogrenciRepository.save(yeniOgrenci);
    }

    public List<Ogrenci> tumOgrencileriGetir() {
        return ogrenciRepository.findAll();
    }

    public List<Map<String, Object>> tumOgrencileriHafifGetir() {
        List<Ogrenci> ogrenciler = ogrenciRepository.findAll();
        List<Map<String, Object>> hafifListe = new ArrayList<>();
        for (Ogrenci o : ogrenciler) {
            Map<String, Object> map = new HashMap<>();
            map.put("ogrenciId", o.getOgrenciId());
            map.put("ogrenciNo", o.getOgrenciNo());
            map.put("ogrenciAdSoyad", o.getOgrenciAdSoyad());
            map.put("adSoyad", o.getOgrenciAdSoyad());
            hafifListe.add(map);
        }
        return hafifListe;
    }

    public Ogrenci ogrenciGetirByNo(String ogrenciNo) {
        return ogrenciRepository.findByOgrenciNo(ogrenciNo)
                .orElseThrow(() -> new RuntimeException("Öğrenci bulunamadı: " + ogrenciNo));
    }

    public Ogrenci ogrenciGuncelle(String ogrenciNo, String yeniAdSoyad, String yeniYuzVeri) {
        Ogrenci ogrenci = ogrenciGetirByNo(ogrenciNo);
        if (yeniAdSoyad != null && !yeniAdSoyad.isEmpty()) {
            ogrenci.setOgrenciAdSoyad(yeniAdSoyad);
        }
        if (yeniYuzVeri != null && !yeniYuzVeri.isEmpty()) {
            ogrenci.setOgrenciYuzVeri(yeniYuzVeri);
        }
        return ogrenciRepository.save(ogrenci);
    }

    @Transactional
    public void ogrenciSil(Integer ogrenciId) {
        Ogrenci ogrenci = ogrenciRepository.findById(ogrenciId)
                .orElseThrow(() -> new RuntimeException("Silinecek öğrenci bulunamadı!"));
        yoklamaRepository.deleteByOgrenci(ogrenci);
        dersOgrenciRepository.deleteByOgrenci(ogrenci);
        ogrenciRepository.delete(ogrenci);
    }

    // ==================== DERSE ÖĞRENCİ ATAMA İŞLEMLERİ ====================

    public DersOgrenci derseOgrenciKaydet(Integer dersId, String ogrenciNo) {
        Ders ders = dersRepository.findById(dersId)
                .orElseThrow(() -> new RuntimeException("Ders bulunamadı!"));
        Ogrenci ogrenci = ogrenciRepository.findByOgrenciNo(ogrenciNo)
                .orElseThrow(() -> new RuntimeException("Öğrenci bulunamadı: " + ogrenciNo));

        if (dersOgrenciRepository.existsByDersAndOgrenci(ders, ogrenci)) {
            throw new RuntimeException("Öğrenci zaten bu derse kayıtlı!");
        }

        DersOgrenci kayit = new DersOgrenci();
        kayit.setDers(ders);
        kayit.setOgrenci(ogrenci);
        kayit.setKayitTarihi(LocalDate.now());
        return dersOgrenciRepository.save(kayit);
    }

    @Transactional
    public void derstenOgrenciCikar(Integer dersId, String ogrenciNo) {
        Ders ders = dersRepository.findById(dersId)
                .orElseThrow(() -> new RuntimeException("Ders bulunamadı!"));
        Ogrenci ogrenci = ogrenciRepository.findByOgrenciNo(ogrenciNo)
                .orElseThrow(() -> new RuntimeException("Öğrenci bulunamadı: " + ogrenciNo));

        DersOgrenci kayit = dersOgrenciRepository.findByDersAndOgrenci(ders, ogrenci)
                .orElseThrow(() -> new RuntimeException("Öğrenci bu derse kayıtlı değil!"));

        dersOgrenciRepository.delete(kayit);
    }

    public List<Map<String, Object>> derseKayitliOgrencileriGetir(Integer dersId) {
        Ders ders = dersRepository.findById(dersId)
                .orElseThrow(() -> new RuntimeException("Ders bulunamadı!"));
        List<DersOgrenci> kayitlar = dersOgrenciRepository.findByDers(ders);
        List<Map<String, Object>> ogrenciListesi = new ArrayList<>();
        for (DersOgrenci k : kayitlar) {
            Ogrenci o = k.getOgrenci();
            Map<String, Object> map = new HashMap<>();
            map.put("kayitId", k.getKayitId());
            map.put("ogrenciId", o.getOgrenciId());
            map.put("ogrenciNo", o.getOgrenciNo());
            map.put("ogrenciAdSoyad", o.getOgrenciAdSoyad());
            map.put("adSoyad", o.getOgrenciAdSoyad());
            map.put("kayitTarihi", k.getKayitTarihi().toString());
            ogrenciListesi.add(map);
        }
        return ogrenciListesi;
    }

    // ==================== YOKLAMA İŞLEMLERİ ====================

    public String yoklamaAl(Integer dersId, String ogrenciNo) {
        Ders ders = dersRepository.findById(dersId)
                .orElseThrow(() -> new RuntimeException("Ders bulunamadı!"));

        Ogrenci ogrenci = ogrenciRepository.findByOgrenciNo(ogrenciNo)
                .orElseThrow(() -> new RuntimeException("Öğrenci bulunamadı!"));

        LocalDate bugun = LocalDate.now();

        boolean zatenYoklamaAlindiMi = yoklamaRepository.existsByDersAndOgrenciAndTarih(ders, ogrenci, bugun);
        if (zatenYoklamaAlindiMi) {
            return "IGNORED";
        }

        Yoklama yeniYoklama = new Yoklama();
        yeniYoklama.setDers(ders);
        yeniYoklama.setOgrenci(ogrenci);
        yeniYoklama.setTarih(bugun);

        yoklamaRepository.save(yeniYoklama);
        return "SUCCESS";
    }

    @Transactional
    public int topluYoklamaAl(Integer dersId, List<String> ogrenciNoListesi) {
        Ders ders = dersRepository.findById(dersId)
                .orElseThrow(() -> new RuntimeException("Ders bulunamadı!"));

        if (ogrenciNoListesi == null || ogrenciNoListesi.isEmpty()) {
            return 0;
        }

        LocalDate bugun = LocalDate.now();
        int eklenenSayisi = 0;

        for (String ogrenciNo : ogrenciNoListesi) {
            Optional<Ogrenci> ogrenciOpt = ogrenciRepository.findByOgrenciNo(ogrenciNo);
            if (ogrenciOpt.isPresent()) {
                Ogrenci ogrenci = ogrenciOpt.get();
                boolean zatenYoklamaAlindiMi = yoklamaRepository.existsByDersAndOgrenciAndTarih(ders, ogrenci, bugun);
                if (!zatenYoklamaAlindiMi) {
                    Yoklama yeniYoklama = new Yoklama();
                    yeniYoklama.setDers(ders);
                    yeniYoklama.setOgrenci(ogrenci);
                    yeniYoklama.setTarih(bugun);
                    yoklamaRepository.save(yeniYoklama);
                    eklenenSayisi++;
                }
            }
        }
        return eklenenSayisi;
    }

    public Map<String, Object> yoklamaDurumRaporuGetir(Integer dersId, LocalDate tarih) {
        Ders ders = dersRepository.findById(dersId)
                .orElseThrow(() -> new RuntimeException("Ders bulunamadı!"));

        LocalDate sorguTarihi = (tarih != null) ? tarih : LocalDate.now();

        List<DersOgrenci> kayitliListesi = dersOgrenciRepository.findByDers(ders);
        List<Yoklama> gununYoklamalari = yoklamaRepository.findByDersAndTarih(ders, sorguTarihi);

        Set<Integer> gelenOgrenciIdSet = gununYoklamalari.stream()
                .map(y -> y.getOgrenci().getOgrenciId())
                .collect(Collectors.toSet());

        List<Map<String, Object>> gelenler = new ArrayList<>();
        List<Map<String, Object>> gelmeyenler = new ArrayList<>();

        for (DersOgrenci kayit : kayitliListesi) {
            Ogrenci o = kayit.getOgrenci();
            Map<String, Object> ogrMap = new HashMap<>();
            ogrMap.put("ogrenciId", o.getOgrenciId());
            ogrMap.put("ogrenciNo", o.getOgrenciNo());
            ogrMap.put("ogrenciAdSoyad", o.getOgrenciAdSoyad());
            ogrMap.put("adSoyad", o.getOgrenciAdSoyad());

            if (gelenOgrenciIdSet.contains(o.getOgrenciId())) {
                gelenler.add(ogrMap);
            } else {
                gelmeyenler.add(ogrMap);
            }
        }

        int toplamKayitli = kayitliListesi.size();
        int gelenSayisi = gelenler.size();
        int gelmeyenSayisi = gelmeyenler.size();
        String ozetMetni = gelenSayisi + " Var / " + gelmeyenSayisi + " Yok";

        Map<String, Object> rapor = new LinkedHashMap<>();
        rapor.put("dersId", ders.getDersId());
        rapor.put("dersKodu", ders.getDersKodu());
        rapor.put("dersAdi", ders.getDersAdi());
        rapor.put("tarih", sorguTarihi.toString());
        rapor.put("toplamKayitli", toplamKayitli);
        rapor.put("gelenSayisi", gelenSayisi);
        rapor.put("gelmeyenSayisi", gelmeyenSayisi);
        rapor.put("ozetMetni", ozetMetni);
        rapor.put("gelenler", gelenler);
        rapor.put("gelmeyenler", gelmeyenler);

        return rapor;
    }

    public List<Yoklama> gununYoklamasiniGetir(Integer dersId) {
        return tariheGoreYoklamaGetir(dersId, LocalDate.now());
    }

    public List<Yoklama> tariheGoreYoklamaGetir(Integer dersId, LocalDate tarih) {
        Ders ders = dersRepository.findById(dersId)
                .orElseThrow(() -> new RuntimeException("Ders bulunamadı!"));
        return yoklamaRepository.findByDersAndTarih(ders, tarih);
    }

    public List<Yoklama> dersinTumYoklamalariniGetir(Integer dersId) {
        Ders ders = dersRepository.findById(dersId)
                .orElseThrow(() -> new RuntimeException("Ders bulunamadı!"));
        return yoklamaRepository.findByDers(ders);
    }

    public List<Yoklama> ogrencininYoklamaGecmisiniGetir(String ogrenciNo) {
        Ogrenci ogrenci = ogrenciGetirByNo(ogrenciNo);
        return yoklamaRepository.findByOgrenci(ogrenci);
    }

    public void yoklamaSil(Integer yoklamaId) {
        if (!yoklamaRepository.existsById(yoklamaId)) {
            throw new RuntimeException("Yoklama kaydı bulunamadı!");
        }
        yoklamaRepository.deleteById(yoklamaId);
    }
}
