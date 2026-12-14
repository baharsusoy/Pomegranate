package com.pomegranate.exception;

import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.AuthenticationException;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
import org.springframework.web.servlet.resource.NoResourceFoundException;

import java.util.LinkedHashMap;
import java.util.Map;

@RestControllerAdvice
public class GlobalHataYonetici {

    @ExceptionHandler(KimlikDogrulamaException.class)
    public ResponseEntity<Map<String, Object>> handleKimlikHatasi(KimlikDogrulamaException ex) {
        return hataYaniti(HttpStatus.UNAUTHORIZED, ex.getMessage());
    }

    @ExceptionHandler(AuthenticationException.class)
    public ResponseEntity<Map<String, Object>> handleSpringAuthentication(AuthenticationException ex) {
        return hataYaniti(HttpStatus.UNAUTHORIZED, "Kimlik doğrulama başarısız: " + ex.getMessage());
    }

    @ExceptionHandler(YetkisizErisimException.class)
    public ResponseEntity<Map<String, Object>> handleYetkisizErisim(YetkisizErisimException ex) {
        return hataYaniti(HttpStatus.FORBIDDEN, ex.getMessage());
    }

    @ExceptionHandler(AccessDeniedException.class)
    public ResponseEntity<Map<String, Object>> handleSpringAccessDenied(AccessDeniedException ex) {
        return hataYaniti(HttpStatus.FORBIDDEN, "Bu işlem için yetkiniz bulunmuyor.");
    }

    @ExceptionHandler(KayitBulunamadiException.class)
    public ResponseEntity<Map<String, Object>> handleNotFound(KayitBulunamadiException ex) {
        return hataYaniti(HttpStatus.NOT_FOUND, ex.getMessage());
    }

    @ExceptionHandler(CakismaException.class)
    public ResponseEntity<Map<String, Object>> handleConflict(CakismaException ex) {
        return hataYaniti(HttpStatus.CONFLICT, ex.getMessage());
    }

    @ExceptionHandler(GecersizIstekException.class)
    public ResponseEntity<Map<String, Object>> handleBadRequest(GecersizIstekException ex) {
        return hataYaniti(HttpStatus.BAD_REQUEST, ex.getMessage());
    }

    @ExceptionHandler(MethodArgumentTypeMismatchException.class)
    public ResponseEntity<Map<String, Object>> handleTypeMismatch(MethodArgumentTypeMismatchException ex) {
        String mesaj = "Geçersiz parametre değeri (" + ex.getName() + "): " + ex.getValue();
        return hataYaniti(HttpStatus.BAD_REQUEST, mesaj);
    }

    @ExceptionHandler(MissingServletRequestParameterException.class)
    public ResponseEntity<Map<String, Object>> handleMissingParam(MissingServletRequestParameterException ex) {
        return hataYaniti(HttpStatus.BAD_REQUEST, "Eksik zorunlu parametre: " + ex.getParameterName());
    }

    @ExceptionHandler(HttpMessageNotReadableException.class)
    public ResponseEntity<Map<String, Object>> handleUnreadableJson(HttpMessageNotReadableException ex) {
        return hataYaniti(HttpStatus.BAD_REQUEST, "Geçersiz veya eksik JSON istek gövdesi.");
    }

    @ExceptionHandler(DataIntegrityViolationException.class)
    public ResponseEntity<Map<String, Object>> handleDataIntegrity(DataIntegrityViolationException ex) {
        return hataYaniti(HttpStatus.CONFLICT,
                "Veri bütünlüğü kısıtlaması ihlal edildi (mükerrer kayıt veya ilişkili veri çakışması).");
    }

    @ExceptionHandler(NoResourceFoundException.class)
    public ResponseEntity<Map<String, Object>> handleNoResource(NoResourceFoundException ex) {
        return hataYaniti(HttpStatus.NOT_FOUND, "İstenen uç nokta bulunamadı: " + ex.getResourcePath());
    }

    @ExceptionHandler(Exception.class)
    public ResponseEntity<Map<String, Object>> handleGeneral(Exception ex) {
        return hataYaniti(HttpStatus.INTERNAL_SERVER_ERROR,
                ex.getMessage() != null ? ex.getMessage() : "Beklenmeyen sunucu hatası oluştu.");
    }

    private ResponseEntity<Map<String, Object>> hataYaniti(HttpStatus status, String message) {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("status", "error");
        body.put("message", message);
        return ResponseEntity.status(status)
                .contentType(org.springframework.http.MediaType.APPLICATION_JSON)
                .body(body);
    }
}
