package com.pomegranate.dto;

import com.pomegranate.entity.OturumDurumu;

import java.time.LocalDate;
import java.time.OffsetDateTime;

public record YoklamaSatirDto(
        Integer yoklamaId,
        Integer ogrenciId,
        String ogrenciNo,
        String ogrenciAdSoyad,
        Integer dersId,
        String dersKodu,
        String dersAdi,
        LocalDate tarih,
        Integer oturumId,
        String oturumBaslik,
        OturumDurumu oturumDurum,
        OffsetDateTime kayitZamani,
        String kaynak
) {
}
