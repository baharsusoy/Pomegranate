package com.pomegranate.entity;

import jakarta.persistence.*;
import java.time.LocalDate;

@Entity
@Table(name = "ders_ogrenci", uniqueConstraints = {
        @UniqueConstraint(name = "uk_ders_ogrenci", columnNames = {"ders_id", "ogrenci_id"})
})
public class DersOgrenci {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "kayit_id")
    private Integer kayitId;

    @ManyToOne
    @JoinColumn(name = "ders_id", nullable = false)
    private Ders ders;

    @ManyToOne
    @JoinColumn(name = "ogrenci_id", nullable = false)
    private Ogrenci ogrenci;

    @Column(name = "kayit_tarihi", nullable = false)
    private LocalDate kayitTarihi = LocalDate.now();

    // --- Getter ve Setter Metotları ---
    public Integer getKayitId() { return kayitId; }
    public void setKayitId(Integer kayitId) { this.kayitId = kayitId; }

    public Ders getDers() { return ders; }
    public void setDers(Ders ders) { this.ders = ders; }

    public Ogrenci getOgrenci() { return ogrenci; }
    public void setOgrenci(Ogrenci ogrenci) { this.ogrenci = ogrenci; }

    public LocalDate getKayitTarihi() { return kayitTarihi; }
    public void setKayitTarihi(LocalDate kayitTarihi) { this.kayitTarihi = kayitTarihi; }
}
