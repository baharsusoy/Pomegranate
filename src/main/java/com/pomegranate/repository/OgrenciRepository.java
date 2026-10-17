package com.pomegranate.repository;

import com.pomegranate.entity.Ogrenci;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.Optional;

@Repository
public interface OgrenciRepository extends JpaRepository<Ogrenci, Integer> {
    Optional<Ogrenci> findByOgrenciNo(String ogrenciNo);
}