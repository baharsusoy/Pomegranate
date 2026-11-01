package com.pomegranate.repository;

import com.pomegranate.entity.Ders;
import com.pomegranate.entity.Ogrenci;
import com.pomegranate.entity.Yoklama;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.util.List;

@Repository
public interface YoklamaRepository extends JpaRepository<Yoklama, Integer> {
    boolean existsByDersAndOgrenciAndTarih(Ders ders, Ogrenci ogrenci, LocalDate tarih);
    // Belirli bir dersin, belirli bir tarihteki (bugünkü) tüm yoklama listesini getirir
    List<Yoklama> findByDersAndTarih(Ders ders, LocalDate tarih);

    // Bir dersin bugüne kadarki TÜM yoklama geçmişini getirir
    List<Yoklama> findByDers(Ders ders);

    // Bir öğrencinin katıldığı TÜM derslerin yoklama geçmişini getirir
    List<Yoklama> findByOgrenci(Ogrenci ogrenci);

    @Transactional
    void deleteByDers(Ders ders);

    @Transactional
    void deleteByOgrenci(Ogrenci ogrenci);
}
