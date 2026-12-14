package com.pomegranate.repository;

import com.pomegranate.dto.YoklamaSahipDto;
import com.pomegranate.dto.YoklamaSatirDto;
import com.pomegranate.entity.Ders;
import com.pomegranate.entity.Ogrenci;
import com.pomegranate.entity.Yoklama;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDate;
import java.util.List;
import java.util.Optional;
import java.util.Set;

@Repository
public interface YoklamaRepository extends JpaRepository<Yoklama, Integer> {

    boolean existsByDersAndOgrenciAndTarih(Ders ders, Ogrenci ogrenci, LocalDate tarih);

    boolean existsByOturum_OturumIdAndOgrenci_OgrenciId(Integer oturumId, Integer ogrenciId);

    long countByOturum_OturumId(Integer oturumId);

    @Query("SELECT y.ogrenci.ogrenciId FROM Yoklama y WHERE y.oturum.oturumId = :oturumId")
    Set<Integer> findOgrenciIdleriByOturumId(@Param("oturumId") Integer oturumId);

    @Query("SELECT y.oturum.oturumId, COUNT(y.yoklamaId) FROM Yoklama y WHERE y.ders.dersId = :dersId GROUP BY y.oturum.oturumId")
    List<Object[]> countGroupByOturumForDers(@Param("dersId") Integer dersId);

    @Query("""
            SELECT new com.pomegranate.dto.YoklamaSahipDto(y.yoklamaId, d.dersId, h.hocaId)
            FROM Yoklama y
            JOIN y.ders d
            LEFT JOIN d.hoca h
            WHERE y.yoklamaId = :yoklamaId
            """)
    Optional<YoklamaSahipDto> findSahipBilgisiByYoklamaId(@Param("yoklamaId") Integer yoklamaId);

    @Query("""
            SELECT new com.pomegranate.dto.YoklamaSatirDto(
                y.yoklamaId,
                o.ogrenciId,
                o.ogrenciNo,
                o.ogrenciAdSoyad,
                d.dersId,
                d.dersKodu,
                d.dersAdi,
                y.tarih,
                ot.oturumId,
                ot.baslik,
                ot.durum,
                y.kayitZamani,
                y.kaynak
            )
            FROM Yoklama y
            JOIN y.ogrenci o
            JOIN y.ders d
            JOIN y.oturum ot
            WHERE ot.oturumId = :oturumId
            ORDER BY y.kayitZamani ASC, y.yoklamaId ASC
            """)
    List<YoklamaSatirDto> findSatirlarByOturumId(@Param("oturumId") Integer oturumId);

    @Query("""
            SELECT new com.pomegranate.dto.YoklamaSatirDto(
                y.yoklamaId,
                o.ogrenciId,
                o.ogrenciNo,
                o.ogrenciAdSoyad,
                d.dersId,
                d.dersKodu,
                d.dersAdi,
                y.tarih,
                ot.oturumId,
                ot.baslik,
                ot.durum,
                y.kayitZamani,
                y.kaynak
            )
            FROM Yoklama y
            JOIN y.ogrenci o
            JOIN y.ders d
            JOIN y.oturum ot
            WHERE d.dersId = :dersId
              AND y.tarih = :tarih
            ORDER BY y.kayitZamani ASC, y.yoklamaId ASC
            """)
    List<YoklamaSatirDto> findSatirlarByDersIdAndTarih(@Param("dersId") Integer dersId, @Param("tarih") LocalDate tarih);

    @Query("""
            SELECT new com.pomegranate.dto.YoklamaSatirDto(
                y.yoklamaId,
                o.ogrenciId,
                o.ogrenciNo,
                o.ogrenciAdSoyad,
                d.dersId,
                d.dersKodu,
                d.dersAdi,
                y.tarih,
                ot.oturumId,
                ot.baslik,
                ot.durum,
                y.kayitZamani,
                y.kaynak
            )
            FROM Yoklama y
            JOIN y.ogrenci o
            JOIN y.ders d
            JOIN y.oturum ot
            WHERE d.dersId = :dersId
            ORDER BY y.tarih DESC, y.kayitZamani DESC, y.yoklamaId DESC
            """)
    List<YoklamaSatirDto> findSatirlarByDersId(@Param("dersId") Integer dersId);

    @Query("""
            SELECT new com.pomegranate.dto.YoklamaSatirDto(
                y.yoklamaId,
                o.ogrenciId,
                o.ogrenciNo,
                o.ogrenciAdSoyad,
                d.dersId,
                d.dersKodu,
                d.dersAdi,
                y.tarih,
                ot.oturumId,
                ot.baslik,
                ot.durum,
                y.kayitZamani,
                y.kaynak
            )
            FROM Yoklama y
            JOIN y.ogrenci o
            JOIN y.ders d
            JOIN y.oturum ot
            WHERE o.ogrenciId = :ogrenciId
            ORDER BY y.tarih DESC, y.kayitZamani DESC, y.yoklamaId DESC
            """)
    List<YoklamaSatirDto> findSatirlarByOgrenciId(@Param("ogrenciId") Integer ogrenciId);

    @Query("""
            SELECT new com.pomegranate.dto.YoklamaSatirDto(
                y.yoklamaId,
                o.ogrenciId,
                o.ogrenciNo,
                o.ogrenciAdSoyad,
                d.dersId,
                d.dersKodu,
                d.dersAdi,
                y.tarih,
                ot.oturumId,
                ot.baslik,
                ot.durum,
                y.kayitZamani,
                y.kaynak
            )
            FROM Yoklama y
            JOIN y.ogrenci o
            JOIN y.ders d
            JOIN d.hoca h
            JOIN y.oturum ot
            WHERE o.ogrenciId = :ogrenciId
              AND h.hocaId = :hocaId
            ORDER BY y.tarih DESC, y.kayitZamani DESC, y.yoklamaId DESC
            """)
    List<YoklamaSatirDto> findSatirlarByOgrenciIdAndHocaId(@Param("ogrenciId") Integer ogrenciId, @Param("hocaId") Integer hocaId);

    List<Yoklama> findByDersAndTarih(Ders ders, LocalDate tarih);

    List<Yoklama> findByDers(Ders ders);

    List<Yoklama> findByOgrenci(Ogrenci ogrenci);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM Yoklama y WHERE y.ders = :ders")
    void deleteByDers(@Param("ders") Ders ders);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM Yoklama y WHERE y.ders.dersId = :dersId")
    int deleteByDersId(@Param("dersId") Integer dersId);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM Yoklama y WHERE y.ogrenci = :ogrenci")
    void deleteByOgrenci(@Param("ogrenci") Ogrenci ogrenci);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM Yoklama y WHERE y.ogrenci.ogrenciId = :ogrenciId")
    int deleteByOgrenciId(@Param("ogrenciId") Integer ogrenciId);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM Yoklama y WHERE y.oturum.oturumId = :oturumId")
    int deleteByOturumId(@Param("oturumId") Integer oturumId);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM Yoklama y WHERE y.yoklamaId = :yoklamaId")
    int deleteByYoklamaIdDirect(@Param("yoklamaId") Integer yoklamaId);
}
