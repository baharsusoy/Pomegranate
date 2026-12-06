package com.pomegranate.dto;

import java.time.LocalDate;

public record KayitliOgrenciDto(
        Integer kayitId,
        Integer ogrenciId,
        String ogrenciNo,
        String ogrenciAdSoyad,
        LocalDate kayitTarihi,
        boolean yuzKayitli
) {
}
