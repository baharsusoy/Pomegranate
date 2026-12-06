package com.pomegranate.repository;

import com.pomegranate.entity.Ders;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.util.Optional;

@Repository
public interface DersRepository extends JpaRepository<Ders, Integer> {
    Optional<Ders> findByDersKodu(String dersKodu);

    boolean existsByDersKoduIgnoreCase(String dersKodu);

    @Modifying(clearAutomatically = true, flushAutomatically = true)
    @Transactional
    @Query("DELETE FROM Ders d WHERE d.dersId = :dersId")
    int deleteByDersIdDirect(@Param("dersId") Integer dersId);
}
