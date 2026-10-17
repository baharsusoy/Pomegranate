package com.pomegranate.service;

import com.pomegranate.entity.Ders;
import com.pomegranate.entity.Ogrenci;
import com.pomegranate.entity.Yoklama;
import com.pomegranate.repository.DersRepository;
import com.pomegranate.repository.OgrenciRepository;
import com.pomegranate.repository.YoklamaRepository;
import org.springframework.stereotype.Service;

import java.time.LocalDate;
import java.util.Optional;

@Service
public class YoklamaService {

    private final OgrenciRepository ogrenciRepository;
    private final DersRepository dersRepository;
    private final YoklamaRepository yoklamaRepository;

    // Constructor Injection: Spring Boot, arka planda repository'leri buraya otomatik bağlar.
    public YoklamaService(OgrenciRepository ogrenciRepository, DersRepository dersRepository, YoklamaRepository yoklamaRepository) {
        this.ogrenciRepository = ogrenciRepository;
        this.dersRepository = dersRepository;
        this.yoklamaRepository = yoklamaRepository;
    }

    // 1. ENROLLMENT (YÜZ KAYIT) İŞLEMİ
    public Ogrenci ogrenciKaydet(String ogrenciNo, String adSoyad, String yuzVeri) {
        // Öğrenci numarası benzersiz (UNIQUE) olmalı, önce bir kontrol edelim:
        Optional<Ogrenci> mevcutOgrenci = ogrenciRepository.findByOgrenciNo(ogrenciNo);
        if (mevcutOgrenci.isPresent()) {
            throw new RuntimeException("Bu numaraya ait bir öğrenci zaten sistemde var!");
        }

        Ogrenci yeniOgrenci = new Ogrenci();
        yeniOgrenci.setOgrenciNo(ogrenciNo);
        yeniOgrenci.setOgrenciAdSoyad(adSoyad);
        yeniOgrenci.setOgrenciYuzVeri(yuzVeri);

        // Veritabanına INSERT yapar
        return ogrenciRepository.save(yeniOgrenci);
    }

    // 2. CANLI TARAMA (ATTENDANCE) İŞLEMİ
    public String yoklamaAl(Integer dersId, String ogrenciNo) {

        // 1. Dersi bul (Yoksa hata fırlat)
        Ders ders = dersRepository.findById(dersId)
                .orElseThrow(() -> new RuntimeException("Ders bulunamadı!"));

        // 2. Öğrenciyi bul (Yoksa hata fırlat)
        Ogrenci ogrenci = ogrenciRepository.findByOgrenciNo(ogrenciNo)
                .orElseThrow(() -> new RuntimeException("Öğrenci bulunamadı!"));

        LocalDate bugun = LocalDate.now();

        // 3. SESSİZ YOKSAYMA (Silent Ignore) KONTROLÜ
        // Veritabanına soruyoruz: "Bu ders, bu öğrenci ve bu tarih daha önce eşleşti mi?"
        boolean zatenYoklamaAlindiMi = yoklamaRepository.existsByDersAndOgrenciAndTarih(ders, ogrenci, bugun);

        if (zatenYoklamaAlindiMi) {
            // Kamera öğrenciyi saniyede 10 kere okusa bile, kayıtlı olduğu için veritabanına dokunmuyoruz.
            return "IGNORED";
        }

        // 4. İlk kez görülüyorsa yoklama at!
        Yoklama yeniYoklama = new Yoklama();
        yeniYoklama.setDers(ders);
        yeniYoklama.setOgrenci(ogrenci);
        yeniYoklama.setTarih(bugun); // Entity içinde default olsa da garantiye alıyoruz

        yoklamaRepository.save(yeniYoklama); // Veritabanına INSERT yapar

        return "SUCCESS";
    }
}