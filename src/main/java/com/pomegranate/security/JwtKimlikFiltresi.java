package com.pomegranate.security;

import com.pomegranate.entity.Hoca;
import com.pomegranate.repository.HocaRepository;
import io.jsonwebtoken.Claims;
import io.jsonwebtoken.ExpiredJwtException;
import io.jsonwebtoken.JwtException;
import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.web.authentication.WebAuthenticationDetailsSource;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import java.io.IOException;
import java.util.List;
import java.util.Optional;

@Component
public class JwtKimlikFiltresi extends OncePerRequestFilter {

    public static final String JWT_HATA_ATTR = "jwt_hata_mesaji";

    private final JwtServisi jwtServisi;
    private final HocaRepository hocaRepository;

    public JwtKimlikFiltresi(JwtServisi jwtServisi, HocaRepository hocaRepository) {
        this.jwtServisi = jwtServisi;
        this.hocaRepository = hocaRepository;
    }

    @Override
    protected boolean shouldNotFilter(HttpServletRequest request) {
        if (HttpMethod.OPTIONS.matches(request.getMethod())) {
            return true;
        }
        String path = request.getServletPath();
        if (path == null || path.isEmpty()) {
            path = request.getRequestURI();
        }
        return "/api/auth/login".equals(path)
                || "/api/auth/register".equals(path)
                || "/api/auth/available-courses".equals(path)
                || path.startsWith("/actuator/health");
    }

    @Override
    protected void doFilterInternal(HttpServletRequest request,
                                    HttpServletResponse response,
                                    FilterChain filterChain) throws ServletException, IOException {
        String authHeader = request.getHeader(HttpHeaders.AUTHORIZATION);

        if (authHeader == null || !authHeader.regionMatches(true, 0, "Bearer ", 0, 7)) {
            filterChain.doFilter(request, response);
            return;
        }

        String token = authHeader.substring(7).trim();
        if (token.isEmpty()) {
            request.setAttribute(JWT_HATA_ATTR, "Kimlik doğrulama token'ı boş.");
            SecurityContextHolder.clearContext();
            filterChain.doFilter(request, response);
            return;
        }

        try {
            Claims claims = jwtServisi.claimsCozumle(token);
            Integer hocaId = Integer.valueOf(claims.getSubject());

            Optional<Hoca> hocaOpt = hocaRepository.findById(hocaId);
            if (hocaOpt.isEmpty()) {
                request.setAttribute(JWT_HATA_ATTR, "Token'a ait kullanıcı hesabı bulunamadı.");
                SecurityContextHolder.clearContext();
                filterChain.doFilter(request, response);
                return;
            }

            Hoca hoca = hocaOpt.get();
            if (!hoca.isAktif()) {
                request.setAttribute(JWT_HATA_ATTR, "Kullanıcı hesabı pasif durumda.");
                SecurityContextHolder.clearContext();
                filterChain.doFilter(request, response);
                return;
            }

            AktifKullanici aktifKullanici = new AktifKullanici(
                    hoca.getHocaId(),
                    hoca.getKullaniciAdi(),
                    hoca.getAdSoyad(),
                    hoca.getRol()
            );

            UsernamePasswordAuthenticationToken authToken = new UsernamePasswordAuthenticationToken(
                    aktifKullanici,
                    null,
                    List.of(new SimpleGrantedAuthority("ROLE_" + hoca.getRol().name()))
            );
            authToken.setDetails(new WebAuthenticationDetailsSource().buildDetails(request));
            SecurityContextHolder.getContext().setAuthentication(authToken);
        } catch (ExpiredJwtException ex) {
            request.setAttribute(JWT_HATA_ATTR, "Oturum süresi dolmuş. Lütfen tekrar giriş yapın.");
            SecurityContextHolder.clearContext();
        } catch (JwtException | IllegalArgumentException ex) {
            request.setAttribute(JWT_HATA_ATTR, "Geçersiz kimlik doğrulama token'ı.");
            SecurityContextHolder.clearContext();
        }

        filterChain.doFilter(request, response);
    }
}
