package com.pomegranate.security;

import com.pomegranate.entity.Hoca;
import io.jsonwebtoken.Claims;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import javax.crypto.SecretKey;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Date;

@Service
public class JwtServisi {

    private final SecretKey imzaAnahtari;
    private final long gecerlilikDakika;

    public JwtServisi(
            @Value("${app.jwt.secret}") String secret,
            @Value("${app.jwt.expiration-minutes:720}") long gecerlilikDakika) {
        if (secret == null || secret.getBytes(StandardCharsets.UTF_8).length < 32) {
            throw new IllegalStateException("JWT_SECRET en az 32 bayt (256-bit) uzunluğunda olmalıdır.");
        }
        this.imzaAnahtari = Keys.hmacShaKeyFor(secret.getBytes(StandardCharsets.UTF_8));
        this.gecerlilikDakika = gecerlilikDakika > 0 ? gecerlilikDakika : 720;
    }

    public String tokenUret(Hoca hoca) {
        Instant simdi = Instant.now();
        Instant bitis = simdi.plus(gecerlilikDakika, ChronoUnit.MINUTES);

        return Jwts.builder()
                .subject(String.valueOf(hoca.getHocaId()))
                .claim("hocaId", hoca.getHocaId())
                .claim("kullaniciAdi", hoca.getKullaniciAdi())
                .claim("rol", hoca.getRol().name())
                .issuedAt(Date.from(simdi))
                .expiration(Date.from(bitis))
                .signWith(imzaAnahtari, Jwts.SIG.HS256)
                .compact();
    }

    public Claims claimsCozumle(String token) {
        return Jwts.parser()
                .verifyWith(imzaAnahtari)
                .build()
                .parseSignedClaims(token)
                .getPayload();
    }

    public long getGecerlilikDakika() {
        return gecerlilikDakika;
    }
}
