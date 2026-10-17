package com.pomegranate.repository;

import com.pomegranate.entity.Ders;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.Optional;

@Repository
public interface DersRepository extends JpaRepository<Ders, Integer> {
    Optional<Ders> findByDersKodu(String dersKodu);
}