package com.pomegranate.entity;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import jakarta.persistence.*;
import org.hibernate.annotations.OnDelete;
import org.hibernate.annotations.OnDeleteAction;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;

@Entity
@Table(name = "yoklama", uniqueConstraints = {
        @UniqueConstraint(name = "uk_oturum_ogrenci", columnNames = {"oturum_id", "ogrenci_id"})
})
@JsonIgnoreProperties({"hibernateLazyInitializer", "handler"})
public class Yoklama {

    private static final ZoneId ISTANBUL = ZoneId.of("Europe/Istanbul");

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "yoklama_id")
    private Integer yoklamaId;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "oturum_id", nullable = false, foreignKey = @ForeignKey(name = "fk_yoklama_oturum"))
    @OnDelete(action = OnDeleteAction.CASCADE)
    private YoklamaOturumu oturum;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "ders_id", nullable = false, foreignKey = @ForeignKey(name = "fk_yoklama_ders"))
    @OnDelete(action = OnDeleteAction.CASCADE)
    private Ders ders;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "ogrenci_id", nullable = false, foreignKey = @ForeignKey(name = "fk_yoklama_ogrenci"))
    @OnDelete(action = OnDeleteAction.CASCADE)
    private Ogrenci ogrenci;

    @Column(name = "tarih", nullable = false)
    private LocalDate tarih = LocalDate.now(ISTANBUL);

    @Column(name = "kayit_zamani", nullable = false, columnDefinition = "TIMESTAMPTZ")
    private OffsetDateTime kayitZamani = OffsetDateTime.now(ISTANBUL);

    @Column(name = "kaynak", nullable = false, length = 20)
    private String kaynak = "CANLI";

    // --- Getter ve Setter Metotları ---
    public Integer getYoklamaId() { return yoklamaId; }
    public void setYoklamaId(Integer yoklamaId) { this.yoklamaId = yoklamaId; }

    public YoklamaOturumu getOturum() { return oturum; }
    public void setOturum(YoklamaOturumu oturum) { this.oturum = oturum; }

    public Ders getDers() { return ders; }
    public void setDers(Ders ders) { this.ders = ders; }

    public Ogrenci getOgrenci() { return ogrenci; }
    public void setOgrenci(Ogrenci ogrenci) { this.ogrenci = ogrenci; }

    public LocalDate getTarih() { return tarih; }
    public void setTarih(LocalDate tarih) { this.tarih = tarih; }

    public OffsetDateTime getKayitZamani() { return kayitZamani; }
    public void setKayitZamani(OffsetDateTime kayitZamani) { this.kayitZamani = kayitZamani; }

    public String getKaynak() { return kaynak; }
    public void setKaynak(String kaynak) { this.kaynak = kaynak; }
}
