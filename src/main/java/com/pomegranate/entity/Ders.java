package com.pomegranate.entity;

import jakarta.persistence.*;

@Entity
@Table(name = "dersler")
public class Ders {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "ders_id")
    private Integer dersId;

    @Column(name = "ders_kodu", nullable = false, length = 50)
    private String dersKodu;

    @Column(name = "ders_adi", nullable = false, length = 100)
    private String dersAdi;

    // --- Getter ve Setter Metotları ---
    public Integer getDersId() { return dersId; }
    public void setDersId(Integer dersId) { this.dersId = dersId; }

    public String getDersKodu() { return dersKodu; }
    public void setDersKodu(String dersKodu) { this.dersKodu = dersKodu; }

    public String getDersAdi() { return dersAdi; }
    public void setDersAdi(String dersAdi) { this.dersAdi = dersAdi; }
}