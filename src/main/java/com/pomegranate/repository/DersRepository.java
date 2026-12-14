package com.pomegranate.repository;

import com.pomegranate.entity.Ders;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.Optional;

@Repository
public interface DersRepository extends JpaRepository<Ders, Integer> {

    Optional<Ders> findByDersKodu(String dersKodu);

    boolean existsByDersKoduIgnoreCase(String dersKodu);

    @Query("SELECT d FROM Ders d LEFT JOIN FETCH d.hoca WHERE d.dersId = :dersId")
    Optional<Ders> findByIdWithHoca(@Param("dersId") Integer dersId);

    @Query("SELECT d FROM Ders d LEFT JOIN FETCH d.hoca ORDER BY d.dersId ASC")
    List<Ders> findAllWithHocaOrderByDersIdAsc();

    @Query("SELECT d FROM Ders d JOIN FETCH d.hoca h WHERE h.hocaId = :hocaId ORDER BY d.dersId ASC")
    List<Ders> findByHocaIdWithHocaOrderByDersIdAsc(@Param("hocaId") Integer hocaId);

    @Query("SELECT d FROM Ders d WHERE d.hoca IS NULL ORDER BY d.dersKodu ASC")
    List<Ders> findSahipsizDersler();

    long countByHoca_HocaId(Integer hocaId);

    @Query("SELECT d.hoca.hocaId, COUNT(d.dersId) FROM Ders d WHERE d.hoca IS NOT NULL GROUP BY d.hoca.hocaId")
    List<Object[]> countGroupByHoca();

    /**
     * Atomik ders sahiplenme: yalnızca hoca_id IS NULL ise günceller.
     * Başka bir hoca aynı anda almışsa 0 döner (yarış durumu / race condition koruması).
     */
    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query(value = "UPDATE public.dersler SET hoca_id = :hocaId WHERE ders_id = :dersId AND hoca_id IS NULL", nativeQuery = true)
    int dersiSahiplenAtomik(@Param("dersId") Integer dersId, @Param("hocaId") Integer hocaId);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM Ders d WHERE d.dersId = :dersId")
    int deleteByDersIdDirect(@Param("dersId") Integer dersId);
}
