package com.pomegranate.entity;

import jakarta.persistence.*;

@Entity
@Table(name = "ogrenciler")
public class Ogrenci {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "ogrenci_id")
    private Integer ogrenciId;

    // unique = true ile mükerrer numara kaydını engelliyoruz
    @Column(name = "ogrenci_no", nullable = false, unique = true, length = 50)
    private String ogrenciNo;

    @Column(name = "ogrenci_ad_soyad", nullable = false, length = 100)
    private String ogrenciAdSoyad;

    // Yüz verisi (vektör/hash) çok uzun olabileceği için TEXT tipini zorluyoruz
    @Column(name = "ogrenci_yuz_veri", columnDefinition = "TEXT")
    private String ogrenciYuzVeri;

    // --- Getter ve Setter Metotları ---
    public Integer getOgrenciId() { return ogrenciId; }
    public void setOgrenciId(Integer ogrenciId) { this.ogrenciId = ogrenciId; }

    public String getOgrenciNo() { return ogrenciNo; }
    public void setOgrenciNo(String ogrenciNo) { this.ogrenciNo = ogrenciNo; }

    public String getOgrenciAdSoyad() { return ogrenciAdSoyad; }
    public void setOgrenciAdSoyad(String ogrenciAdSoyad) { this.ogrenciAdSoyad = ogrenciAdSoyad; }

    public String getOgrenciYuzVeri() { return ogrenciYuzVeri; }
    public void setOgrenciYuzVeri(String ogrenciYuzVeri) { this.ogrenciYuzVeri = ogrenciYuzVeri; }
}