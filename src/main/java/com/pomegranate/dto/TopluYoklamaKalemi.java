package com.pomegranate.dto;

import java.time.OffsetDateTime;

public record TopluYoklamaKalemi(
        String ogrenciNo,
        OffsetDateTime zaman
) {
}
