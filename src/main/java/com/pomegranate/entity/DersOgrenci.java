package com.pomegranate.entity;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import jakarta.persistence.*;
import org.hibernate.annotations.OnDelete;
import org.hibernate.annotations.OnDeleteAction;

import java.time.LocalDate;
import java.time.ZoneId;

@Entity
@Table(name = "ders_ogrenci", uniqueConstraints = {
        @UniqueConstraint(name = "uk_ders_ogrenci", columnNames = {"ders_id", "ogrenci_id"})
})
@JsonIgnoreProperties({"hibernateLazyInitializer", "handler"})
public class DersOgrenci {

    private static final ZoneId ISTANBUL = ZoneId.of("Europe/Istanbul");

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "kayit_id")
    private Integer kayitId;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "ders_id", nullable = false, foreignKey = @ForeignKey(name = "fk_ders_ogrenci_ders"))
    @OnDelete(action = OnDeleteAction.CASCADE)
    private Ders ders;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "ogrenci_id", nullable = false, foreignKey = @ForeignKey(name = "fk_ders_ogrenci_ogrenci"))
    @OnDelete(action = OnDeleteAction.CASCADE)
    private Ogrenci ogrenci;

    @Column(name = "kayit_tarihi", nullable = false)
    private LocalDate kayitTarihi = LocalDate.now(ISTANBUL);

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
