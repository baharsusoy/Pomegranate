package com.pomegranate.security;

import com.pomegranate.entity.HocaRol;

public record AktifKullanici(
        Integer hocaId,
        String kullaniciAdi,
        String adSoyad,
        HocaRol rol
) {
    public boolean isAdmin() {
        return rol == HocaRol.ADMIN;
    }
}
