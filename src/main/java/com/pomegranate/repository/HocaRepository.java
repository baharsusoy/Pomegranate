package com.pomegranate.repository;

import com.pomegranate.entity.Hoca;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;

@Repository
public interface HocaRepository extends JpaRepository<Hoca, Integer> {

    @Query("SELECT h FROM Hoca h WHERE LOWER(h.kullaniciAdi) = LOWER(:kullaniciAdi)")
    Optional<Hoca> findByKullaniciAdiIgnoreCase(@Param("kullaniciAdi") String kullaniciAdi);

    @Query("SELECT CASE WHEN COUNT(h) > 0 THEN true ELSE false END FROM Hoca h WHERE LOWER(h.kullaniciAdi) = LOWER(:kullaniciAdi)")
    boolean existsByKullaniciAdiIgnoreCase(@Param("kullaniciAdi") String kullaniciAdi);

    List<Hoca> findAllByOrderByHocaIdAsc();
}
