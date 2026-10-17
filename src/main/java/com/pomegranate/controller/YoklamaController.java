package com.pomegranate.controller;

import com.pomegranate.entity.Ogrenci;
import com.pomegranate.service.YoklamaService;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.HashMap;
import java.util.Map;

@RestController
@RequestMapping("/api")
@CrossOrigin(origins = "*")
public class YoklamaController {

    private final YoklamaService yoklamaService;

    // Service katmanını Controller'a bağlıyoruz
    public YoklamaController(YoklamaService yoklamaService) {
        this.yoklamaService = yoklamaService;
    }

    // 1. KAYIT (ENROLLMENT) UÇ NOKTASI
    @PostMapping("/students/enroll")
    public ResponseEntity<Map<String, Object>> enrollStudent(@RequestBody Map<String, Object> requestData) {
        Map<String, Object> response = new HashMap<>();
        try {
            String adSoyad = (String) requestData.get("adSoyad");
            String ogrenciNo = (String) requestData.get("ogrenciNo");
            String yuzVeri = (String) requestData.get("yuzFotoBase64");

            // Gerçek veritabanı kayıt işlemi
            Ogrenci kaydedilen = yoklamaService.ogrenciKaydet(ogrenciNo, adSoyad, yuzVeri);

            response.put("status", "success");
            response.put("message", "Sisteme başarıyla kaydedildi: " + kaydedilen.getOgrenciAdSoyad());
            return ResponseEntity.ok(response);

        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }

    // 2. CANLI TARAMA (ATTENDANCE SCAN) UÇ NOKTASI
    @PostMapping("/attendance/scan")
    public ResponseEntity<Map<String, Object>> scanAttendance(@RequestBody Map<String, Object> requestData) {
        Map<String, Object> response = new HashMap<>();
        try {
            Integer dersId = (Integer) requestData.get("dersId");
            String ogrenciNo = (String) requestData.get("ogrenciNo");

            // Gerçek yoklama kontrolü ve kayıt işlemi
            String sonuc = yoklamaService.yoklamaAl(dersId, ogrenciNo);

            if ("IGNORED".equals(sonuc)) {
                response.put("status", "ignored");
            } else {
                response.put("status", "success");
                response.put("message", "Yoklama başarıyla eklendi.");
            }
            return ResponseEntity.ok(response);

        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }
}