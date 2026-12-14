package com.pomegranate.repository;

import com.pomegranate.dto.KayitliOgrenciDto;
import com.pomegranate.dto.OgrenciHafifDto;
import com.pomegranate.entity.Ders;
import com.pomegranate.entity.DersOgrenci;
import com.pomegranate.entity.Ogrenci;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Optional;
import java.util.Set;

@Repository
public interface DersOgrenciRepository extends JpaRepository<DersOgrenci, Integer> {

    List<DersOgrenci> findByDers(Ders ders);

    boolean existsByDersAndOgrenci(Ders ders, Ogrenci ogrenci);

    boolean existsByDers_DersIdAndOgrenci_OgrenciId(Integer dersId, Integer ogrenciId);

    Optional<DersOgrenci> findByDersAndOgrenci(Ders ders, Ogrenci ogrenci);

    long countByDers_DersId(Integer dersId);

    @Query("SELECT k.ogrenci.ogrenciId FROM DersOgrenci k WHERE k.ders.dersId = :dersId")
    Set<Integer> findKayitliOgrenciIdleri(@Param("dersId") Integer dersId);

    @Query("""
            SELECT new com.pomegranate.dto.KayitliOgrenciDto(
                k.kayitId,
                o.ogrenciId,
                o.ogrenciNo,
                o.ogrenciAdSoyad,
                k.kayitTarihi,
                CASE WHEN o.ogrenciYuzVeri IS NOT NULL AND LENGTH(TRIM(o.ogrenciYuzVeri)) > 0 THEN true ELSE false END
            )
            FROM DersOgrenci k
            JOIN k.ogrenci o
            WHERE k.ders.dersId = :dersId
            ORDER BY o.ogrenciNo ASC
            """)
    List<KayitliOgrenciDto> findKayitliOgrencilerHafif(@Param("dersId") Integer dersId);

    @Query("""
            SELECT new com.pomegranate.dto.OgrenciHafifDto(
                o.ogrenciId,
                o.ogrenciNo,
                o.ogrenciAdSoyad,
                CASE WHEN o.ogrenciYuzVeri IS NOT NULL AND LENGTH(TRIM(o.ogrenciYuzVeri)) > 0 THEN true ELSE false END
            )
            FROM Ogrenci o
            WHERE NOT EXISTS (
                SELECT 1 FROM DersOgrenci k
                WHERE k.ders.dersId = :dersId
                  AND k.ogrenci.ogrenciId = o.ogrenciId
            )
            ORDER BY o.ogrenciNo ASC
            """)
    List<OgrenciHafifDto> findDerseKayitsizOgrencilerHafif(@Param("dersId") Integer dersId);

    @Query("""
            SELECT o
            FROM DersOgrenci k
            JOIN k.ogrenci o
            WHERE k.ders.dersId = :dersId
            ORDER BY o.ogrenciNo ASC
            """)
    List<Ogrenci> findKayitliOgrencilerYuzVerisiyle(@Param("dersId") Integer dersId);

    @Query("""
            SELECT d
            FROM DersOgrenci k
            JOIN k.ders d
            LEFT JOIN FETCH d.hoca
            WHERE k.ogrenci.ogrenciId = :ogrenciId
            ORDER BY d.dersKodu ASC
            """)
    List<Ders> findDerslerByOgrenciId(@Param("ogrenciId") Integer ogrenciId);

    @Query("""
            SELECT d
            FROM DersOgrenci k
            JOIN k.ders d
            JOIN FETCH d.hoca h
            WHERE k.ogrenci.ogrenciId = :ogrenciId
              AND h.hocaId = :hocaId
            ORDER BY d.dersKodu ASC
            """)
    List<Ders> findDerslerByOgrenciIdAndHocaId(@Param("ogrenciId") Integer ogrenciId, @Param("hocaId") Integer hocaId);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM DersOgrenci k WHERE k.ders = :ders")
    void deleteByDers(@Param("ders") Ders ders);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM DersOgrenci k WHERE k.ders.dersId = :dersId")
    int deleteByDersId(@Param("dersId") Integer dersId);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM DersOgrenci k WHERE k.ogrenci = :ogrenci")
    void deleteByOgrenci(@Param("ogrenci") Ogrenci ogrenci);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM DersOgrenci k WHERE k.ogrenci.ogrenciId = :ogrenciId")
    int deleteByOgrenciId(@Param("ogrenciId") Integer ogrenciId);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM DersOgrenci k WHERE k.ders.dersId = :dersId AND k.ogrenci.ogrenciId = :ogrenciId")
    int deleteByDersIdAndOgrenciId(@Param("dersId") Integer dersId, @Param("ogrenciId") Integer ogrenciId);
}
