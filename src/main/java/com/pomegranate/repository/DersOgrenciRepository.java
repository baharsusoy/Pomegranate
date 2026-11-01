package com.pomegranate.repository;

import com.pomegranate.entity.Ders;
import com.pomegranate.entity.DersOgrenci;
import com.pomegranate.entity.Ogrenci;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Optional;

@Repository
public interface DersOgrenciRepository extends JpaRepository<DersOgrenci, Integer> {

    List<DersOgrenci> findByDers(Ders ders);

    boolean existsByDersAndOgrenci(Ders ders, Ogrenci ogrenci);

    Optional<DersOgrenci> findByDersAndOgrenci(Ders ders, Ogrenci ogrenci);

    @Transactional
    void deleteByDers(Ders ders);

    @Transactional
    void deleteByOgrenci(Ogrenci ogrenci);
}
