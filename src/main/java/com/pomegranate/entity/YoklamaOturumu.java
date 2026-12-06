package com.pomegranate.entity;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import jakarta.persistence.*;
import org.hibernate.annotations.OnDelete;
import org.hibernate.annotations.OnDeleteAction;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneId;

@Entity
@Table(name = "yoklama_oturumlari")
@JsonIgnoreProperties({"hibernateLazyInitializer", "handler"})
public class YoklamaOturumu {

    private static final ZoneId ISTANBUL = ZoneId.of("Europe/Istanbul");

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "oturum_id")
    private Integer oturumId;

    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "ders_id", nullable = false, foreignKey = @ForeignKey(name = "fk_oturum_ders"))
    @OnDelete(action = OnDeleteAction.CASCADE)
    private Ders ders;

    @Column(name = "tarih", nullable = false)
    private LocalDate tarih = LocalDate.now(ISTANBUL);

    @Column(name = "baslik", length = 150)
    private String baslik;

    @Column(name = "aciklama", columnDefinition = "TEXT")
    private String aciklama;

    @Enumerated(EnumType.STRING)
    @Column(name = "durum", nullable = false, length = 20)
    private OturumDurumu durum = OturumDurumu.OPEN;

    @Column(name = "olusturma_zamani", nullable = false, columnDefinition = "TIMESTAMPTZ")
    private OffsetDateTime olusturmaZamani = OffsetDateTime.now(ISTANBUL);

    @Column(name = "kapanis_zamani", columnDefinition = "TIMESTAMPTZ")
    private OffsetDateTime kapanisZamani;

    public boolean isAktifMi() {
        return durum == OturumDurumu.OPEN;
    }

    // --- Getter ve Setter Metotları ---
    public Integer getOturumId() { return oturumId; }
    public void setOturumId(Integer oturumId) { this.oturumId = oturumId; }

    public Ders getDers() { return ders; }
    public void setDers(Ders ders) { this.ders = ders; }

    public LocalDate getTarih() { return tarih; }
    public void setTarih(LocalDate tarih) { this.tarih = tarih; }

    public String getBaslik() { return baslik; }
    public void setBaslik(String baslik) { this.baslik = baslik; }

    public String getAciklama() { return aciklama; }
    public void setAciklama(String aciklama) { this.aciklama = aciklama; }

    public OturumDurumu getDurum() { return durum; }
    public void setDurum(OturumDurumu durum) { this.durum = durum; }

    public OffsetDateTime getOlusturmaZamani() { return olusturmaZamani; }
    public void setOlusturmaZamani(OffsetDateTime olusturmaZamani) { this.olusturmaZamani = olusturmaZamani; }

    public OffsetDateTime getKapanisZamani() { return kapanisZamani; }
    public void setKapanisZamani(OffsetDateTime kapanisZamani) { this.kapanisZamani = kapanisZamani; }
}
