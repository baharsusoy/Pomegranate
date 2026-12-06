package com.pomegranate.repository;

import com.pomegranate.dto.OgrenciHafifDto;
import com.pomegranate.entity.Ogrenci;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.util.Collection;
import java.util.List;
import java.util.Optional;

@Repository
public interface OgrenciRepository extends JpaRepository<Ogrenci, Integer> {
    Optional<Ogrenci> findByOgrenciNo(String ogrenciNo);

    boolean existsByOgrenciNo(String ogrenciNo);

    /**
     * Ağır ogrenci_yuz_veri sütununu veritabanından OKUMADAN hafif öğrenci listesi döner.
     */
    @Query("""
            SELECT new com.pomegranate.dto.OgrenciHafifDto(
                o.ogrenciId,
                o.ogrenciNo,
                o.ogrenciAdSoyad,
                CASE WHEN o.ogrenciYuzVeri IS NOT NULL AND LENGTH(TRIM(o.ogrenciYuzVeri)) > 0 THEN true ELSE false END
            )
            FROM Ogrenci o
            ORDER BY o.ogrenciNo ASC
            """)
    List<OgrenciHafifDto> findAllHafif();

    @Query("""
            SELECT new com.pomegranate.dto.OgrenciHafifDto(
                o.ogrenciId,
                o.ogrenciNo,
                o.ogrenciAdSoyad,
                CASE WHEN o.ogrenciYuzVeri IS NOT NULL AND LENGTH(TRIM(o.ogrenciYuzVeri)) > 0 THEN true ELSE false END
            )
            FROM Ogrenci o
            WHERE o.ogrenciNo = :ogrenciNo
            """)
    Optional<OgrenciHafifDto> findHafifByOgrenciNo(@Param("ogrenciNo") String ogrenciNo);

    @Query("""
            SELECT new com.pomegranate.dto.OgrenciHafifDto(
                o.ogrenciId,
                o.ogrenciNo,
                o.ogrenciAdSoyad,
                CASE WHEN o.ogrenciYuzVeri IS NOT NULL AND LENGTH(TRIM(o.ogrenciYuzVeri)) > 0 THEN true ELSE false END
            )
            FROM Ogrenci o
            WHERE o.ogrenciNo IN :ogrenciNolar
            """)
    List<OgrenciHafifDto> findAllHafifByOgrenciNoIn(@Param("ogrenciNolar") Collection<String> ogrenciNolar);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM Ogrenci o WHERE o.ogrenciId = :ogrenciId")
    int deleteByOgrenciIdDirect(@Param("ogrenciId") Integer ogrenciId);
}
