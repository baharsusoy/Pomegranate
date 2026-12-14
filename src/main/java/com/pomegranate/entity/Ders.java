package com.pomegranate.entity;

import com.fasterxml.jackson.annotation.JsonIgnore;
import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import jakarta.persistence.*;

@Entity
@Table(name = "dersler", uniqueConstraints = {
        @UniqueConstraint(name = "uk_dersler_ders_kodu", columnNames = {"ders_kodu"})
})
@JsonIgnoreProperties({"hibernateLazyInitializer", "handler"})
public class Ders {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    @Column(name = "ders_id")
    private Integer dersId;

    @Column(name = "ders_kodu", nullable = false, unique = true, length = 50)
    private String dersKodu;

    @Column(name = "ders_adi", nullable = false, length = 100)
    private String dersAdi;

    @JsonIgnore
    @ManyToOne(fetch = FetchType.LAZY, optional = true)
    @JoinColumn(name = "hoca_id", nullable = true, foreignKey = @ForeignKey(name = "fk_ders_hoca"))
    private Hoca hoca;

    // --- Getter ve Setter Metotları ---
    public Integer getDersId() { return dersId; }
    public void setDersId(Integer dersId) { this.dersId = dersId; }

    public String getDersKodu() { return dersKodu; }
    public void setDersKodu(String dersKodu) { this.dersKodu = dersKodu; }

    public String getDersAdi() { return dersAdi; }
    public void setDersAdi(String dersAdi) { this.dersAdi = dersAdi; }

    @JsonIgnore
    public Hoca getHoca() { return hoca; }
    public void setHoca(Hoca hoca) { this.hoca = hoca; }
}
