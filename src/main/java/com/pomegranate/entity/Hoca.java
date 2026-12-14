package com.pomegranate.entity;

import com.fasterxml.jackson.annotation.JsonIgnore;
import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import jakarta.persistence.*;

import java.time.OffsetDateTime;
import java.time.ZoneId;

@Entity
@Table(name = "hocalar")
@JsonIgnoreProperties({"hibernateLazyInitializer", "handler"})
public class Hoca {

    private static final ZoneId ISTANBUL = ZoneId.of("Europe/Istanbul");

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "hoca_id")
    private Integer hocaId;

    @Column(name = "ad_soyad", nullable = false, length = 100)
    private String adSoyad;

    @Column(name = "kullanici_adi", nullable = false, length = 50)
    private String kullaniciAdi;

    @Column(name = "email", length = 150)
    private String email;

    @JsonIgnore
    @Column(name = "sifre_hash", nullable = false, length = 255)
    private String sifreHash;

    @Enumerated(EnumType.STRING)
    @Column(name = "rol", nullable = false, length = 20)
    private HocaRol rol = HocaRol.HOCA;

    @Column(name = "aktif", nullable = false)
    private boolean aktif = true;

    @Column(name = "olusturma_zamani", nullable = false, columnDefinition = "TIMESTAMPTZ")
    private OffsetDateTime olusturmaZamani = OffsetDateTime.now(ISTANBUL);

    @Column(name = "guncelleme_zamani", nullable = false, columnDefinition = "TIMESTAMPTZ")
    private OffsetDateTime guncellemeZamani = OffsetDateTime.now(ISTANBUL);

    @Column(name = "son_giris_zamani", columnDefinition = "TIMESTAMPTZ")
    private OffsetDateTime sonGirisZamani;

    // --- Getter ve Setter Metotları ---
    public Integer getHocaId() { return hocaId; }
    public void setHocaId(Integer hocaId) { this.hocaId = hocaId; }

    public String getAdSoyad() { return adSoyad; }
    public void setAdSoyad(String adSoyad) { this.adSoyad = adSoyad; }

    public String getKullaniciAdi() { return kullaniciAdi; }
    public void setKullaniciAdi(String kullaniciAdi) { this.kullaniciAdi = kullaniciAdi; }

    public String getEmail() { return email; }
    public void setEmail(String email) { this.email = email; }

    @JsonIgnore
    public String getSifreHash() { return sifreHash; }
    public void setSifreHash(String sifreHash) { this.sifreHash = sifreHash; }

    public HocaRol getRol() { return rol; }
    public void setRol(HocaRol rol) { this.rol = rol; }

    public boolean isAktif() { return aktif; }
    public void setAktif(boolean aktif) { this.aktif = aktif; }

    public OffsetDateTime getOlusturmaZamani() { return olusturmaZamani; }
    public void setOlusturmaZamani(OffsetDateTime olusturmaZamani) { this.olusturmaZamani = olusturmaZamani; }

    public OffsetDateTime getGuncellemeZamani() { return guncellemeZamani; }
    public void setGuncellemeZamani(OffsetDateTime guncellemeZamani) { this.guncellemeZamani = guncellemeZamani; }

    public OffsetDateTime getSonGirisZamani() { return sonGirisZamani; }
    public void setSonGirisZamani(OffsetDateTime sonGirisZamani) { this.sonGirisZamani = sonGirisZamani; }
}
