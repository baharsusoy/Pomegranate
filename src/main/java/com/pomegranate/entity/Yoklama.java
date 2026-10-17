package com.pomegranate.entity;

import jakarta.persistence.*;
import java.time.LocalDate;

@Entity
// İşte kameranın saniyede 10 kere yüz okusa bile veritabanının hata verip kaydetmemesini sağlayacak o sihirli üçlü kısıtlama!
@Table(name = "yoklama", uniqueConstraints = {
        @UniqueConstraint(name = "tekrar_kayit_onleme", columnNames = {"ders_id", "ogrenci_id", "tarih"})
})
public class Yoklama {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "yoklama_id")
    private Integer yoklamaId;

    // Foreign Key: Dersler tablosuna bağlandık
    @ManyToOne
    @JoinColumn(name = "ders_id", nullable = false)
    private Ders ders;

    // Foreign Key: Ogrenciler tablosuna bağlandık
    @ManyToOne
    @JoinColumn(name = "ogrenci_id", nullable = false)
    private Ogrenci ogrenci;

    // Yoklamanın atıldığı tarih. Varsayılan olarak bugünün tarihini alır.
    @Column(name = "tarih", nullable = false)
    private LocalDate tarih = LocalDate.now();

    // --- Getter ve Setter Metotları ---
    public Integer getYoklamaId() { return yoklamaId; }
    public void setYoklamaId(Integer yoklamaId) { this.yoklamaId = yoklamaId; }

    public Ders getDers() { return ders; }
    public void setDers(Ders ders) { this.ders = ders; }

    public Ogrenci getOgrenci() { return ogrenci; }
    public void setOgrenci(Ogrenci ogrenci) { this.ogrenci = ogrenci; }

    public LocalDate getTarih() { return tarih; }
    public void setTarih(LocalDate tarih) { this.tarih = tarih; }
}