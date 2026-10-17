package com.pomegranate.service;

import com.pomegranate.entity.Ders;
import com.pomegranate.entity.Ogrenci;
import com.pomegranate.entity.Yoklama;
import com.pomegranate.repository.DersRepository;
import com.pomegranate.repository.OgrenciRepository;
import com.pomegranate.repository.YoklamaRepository;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

@Service
public class YoklamaService {

    private final OgrenciRepository ogrenciRepository;
    private final DersRepository dersRepository;
    private final YoklamaRepository yoklamaRepository;

    public YoklamaService(OgrenciRepository ogrenciRepository, DersRepository dersRepository, YoklamaRepository yoklamaRepository) {
        this.ogrenciRepository = ogrenciRepository;
        this.dersRepository = dersRepository;
        this.yoklamaRepository = yoklamaRepository;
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

    public void dersSil(Integer dersId) {
        if (!dersRepository.existsById(dersId)) {
            throw new RuntimeException("Silinecek ders bulunamadı!");
        }
        dersRepository.deleteById(dersId);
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

    public void ogrenciSil(Integer ogrenciId) {
        if (!ogrenciRepository.existsById(ogrenciId)) {
            throw new RuntimeException("Silinecek öğrenci bulunamadı!");
        }
        ogrenciRepository.deleteById(ogrenciId);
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