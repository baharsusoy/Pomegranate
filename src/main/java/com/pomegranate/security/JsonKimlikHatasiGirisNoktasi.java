package com.pomegranate.security;

import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import org.springframework.security.core.AuthenticationException;
import org.springframework.security.web.AuthenticationEntryPoint;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.Map;

@Component
public class JsonKimlikHatasiGirisNoktasi implements AuthenticationEntryPoint {

    private final ObjectMapper objectMapper;

    public JsonKimlikHatasiGirisNoktasi(ObjectMapper objectMapper) {
        this.objectMapper = objectMapper;
    }

    @Override
    public void commence(HttpServletRequest request,
                         HttpServletResponse response,
                         AuthenticationException authException) throws IOException {
        Object ozelMesaj = request.getAttribute(JwtKimlikFiltresi.JWT_HATA_ATTR);
        String mesaj = (ozelMesaj instanceof String s && !s.isBlank())
                ? s
                : "Bu işlem için giriş yapmanız gerekiyor (Authorization: Bearer <token> eksik veya geçersiz).";

        Map<String, Object> body = new LinkedHashMap<>();
        body.put("status", "error");
        body.put("message", mesaj);
        byte[] bytes = objectMapper.writeValueAsBytes(body);

        response.setStatus(HttpServletResponse.SC_UNAUTHORIZED);
        response.setContentType("application/json;charset=UTF-8");
        response.setContentLength(bytes.length);
        response.getOutputStream().write(bytes);
        response.getOutputStream().flush();
    }
}
