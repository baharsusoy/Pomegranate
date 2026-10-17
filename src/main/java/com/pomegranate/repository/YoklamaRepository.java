package com.pomegranate.repository;

import com.pomegranate.entity.Ders;
import com.pomegranate.entity.Ogrenci;
import com.pomegranate.entity.Yoklama;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.time.LocalDate;

@Repository
public interface YoklamaRepository extends JpaRepository<Yoklama, Integer> {
    boolean existsByDersAndOgrenciAndTarih(Ders ders, Ogrenci ogrenci, LocalDate tarih);
}