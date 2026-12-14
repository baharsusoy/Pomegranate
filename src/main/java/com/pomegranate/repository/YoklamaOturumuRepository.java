package com.pomegranate.repository;

import com.pomegranate.entity.OturumDurumu;
import com.pomegranate.entity.YoklamaOturumu;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;

@Repository
public interface YoklamaOturumuRepository extends JpaRepository<YoklamaOturumu, Integer> {

    @Query("""
            SELECT o
            FROM YoklamaOturumu o
            JOIN FETCH o.ders d
            LEFT JOIN FETCH d.hoca
            WHERE o.oturumId = :oturumId
            """)
    Optional<YoklamaOturumu> findByIdWithDers(@Param("oturumId") Integer oturumId);

    @Query("""
            SELECT o
            FROM YoklamaOturumu o
            JOIN FETCH o.ders
            WHERE o.ders.dersId = :dersId
            ORDER BY o.tarih DESC, o.olusturmaZamani DESC, o.oturumId DESC
            """)
    List<YoklamaOturumu> findByDersIdDesc(@Param("dersId") Integer dersId);

    @Query("""
            SELECT o
            FROM YoklamaOturumu o
            JOIN FETCH o.ders
            WHERE o.ders.dersId = :dersId
            ORDER BY o.tarih ASC, o.olusturmaZamani ASC, o.oturumId ASC
            """)
    List<YoklamaOturumu> findByDersIdAsc(@Param("dersId") Integer dersId);

    @Query("""
            SELECT o
            FROM YoklamaOturumu o
            JOIN FETCH o.ders
            WHERE o.ders.dersId = :dersId
              AND o.tarih = :tarih
            ORDER BY o.olusturmaZamani ASC, o.oturumId ASC
            """)
    List<YoklamaOturumu> findByDersIdAndTarihAsc(@Param("dersId") Integer dersId, @Param("tarih") LocalDate tarih);

    @Query("""
            SELECT o
            FROM YoklamaOturumu o
            JOIN FETCH o.ders
            WHERE o.ders.dersId = :dersId
              AND o.durum = :durum
            """)
    Optional<YoklamaOturumu> findByDersIdAndDurum(@Param("dersId") Integer dersId, @Param("durum") OturumDurumu durum);

    boolean existsByDers_DersIdAndDurumAndOturumIdNot(Integer dersId, OturumDurumu durum, Integer oturumId);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM YoklamaOturumu o WHERE o.ders.dersId = :dersId")
    int deleteByDersId(@Param("dersId") Integer dersId);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM YoklamaOturumu o WHERE o.oturumId = :oturumId")
    int deleteByOturumIdDirect(@Param("oturumId") Integer oturumId);
}
