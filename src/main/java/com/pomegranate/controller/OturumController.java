package com.pomegranate.controller;

import com.pomegranate.dto.TopluYoklamaKalemi;
import com.pomegranate.service.YoklamaService;
import com.pomegranate.util.IstekAraclari;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api")
@CrossOrigin(origins = "*")
public class OturumController {

    private final YoklamaService yoklamaService;

    public OturumController(YoklamaService yoklamaService) {
        this.yoklamaService = yoklamaService;
    }

    // 1. Ders İçin Yeni Yoklama Oturumu Aç [POST /api/courses/{dersId}/sessions]
    @PostMapping("/courses/{dersId}/sessions")
    public ResponseEntity<Map<String, Object>> openSession(
            @PathVariable Integer dersId,
            @RequestBody(required = false) Map<String, Object> requestData) {
        LocalDate tarih = IstekAraclari.opsiyonelTarih(requestData, "tarih", LocalDate.now(YoklamaService.ISTANBUL_ZONE));
        String baslik = IstekAraclari.opsiyonelMetin(requestData, "baslik");
        String aciklama = IstekAraclari.opsiyonelMetin(requestData, "aciklama");

        Map<String, Object> oturum = yoklamaService.oturumAc(dersId, tarih, baslik, aciklama);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("message", "Yoklama oturumu açıldı.");
        response.put("data", oturum);
        return ResponseEntity.ok(response);
    }

    // 2. Dersin Tüm Oturumlarını Listele [GET /api/courses/{dersId}/sessions]
    @GetMapping("/courses/{dersId}/sessions")
    public ResponseEntity<List<Map<String, Object>>> getCourseSessions(@PathVariable Integer dersId) {
        return ResponseEntity.ok(yoklamaService.dersinOturumlariniGetir(dersId));
    }

    // 3. Dersin Aktif (OPEN) Oturumunu Sorgula [GET /api/courses/{dersId}/sessions/active]
    @GetMapping("/courses/{dersId}/sessions/active")
    public ResponseEntity<Map<String, Object>> getActiveCourseSession(@PathVariable Integer dersId) {
        List<Map<String, Object>> oturumlar = yoklamaService.dersinOturumlariniGetir(dersId);
        Map<String, Object> acikOturum = oturumlar.stream()
                .filter(o -> Boolean.TRUE.equals(o.get("aktifMi")))
                .findFirst()
                .orElse(null);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("aktifOturumVarMi", acikOturum != null);
        response.put("data", acikOturum);
        return ResponseEntity.ok(response);
    }

    // 4. Tekil Oturum Detayı Getir [GET /api/sessions/{oturumId}]
    @GetMapping("/sessions/{oturumId}")
    public ResponseEntity<Map<String, Object>> getSessionDetail(@PathVariable Integer oturumId) {
        return ResponseEntity.ok(yoklamaService.oturumDetayGetir(oturumId));
    }

    // 5. Oturumu Kapat [PATCH /api/sessions/{oturumId}/close]
    @RequestMapping(value = "/sessions/{oturumId}/close", method = {RequestMethod.PATCH, RequestMethod.POST})
    public ResponseEntity<Map<String, Object>> closeSession(@PathVariable Integer oturumId) {
        Map<String, Object> oturum = yoklamaService.oturumKapat(oturumId);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("message", "Yoklama oturumu kapatıldı.");
        response.put("data", oturum);
        return ResponseEntity.ok(response);
    }

    // 6. Kapalı Oturumu Yeniden Aç [PATCH /api/sessions/{oturumId}/reopen]
    @RequestMapping(value = "/sessions/{oturumId}/reopen", method = {RequestMethod.PATCH, RequestMethod.POST})
    public ResponseEntity<Map<String, Object>> reopenSession(@PathVariable Integer oturumId) {
        Map<String, Object> oturum = yoklamaService.oturumYenidenAc(oturumId);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("message", "Yoklama oturumu yeniden açıldı.");
        response.put("data", oturum);
        return ResponseEntity.ok(response);
    }

    // 7. Oturumu ve Bağlı Yoklama Kayıtlarını Sil [DELETE /api/sessions/{oturumId}]
    @DeleteMapping("/sessions/{oturumId}")
    public ResponseEntity<Map<String, Object>> deleteSession(@PathVariable Integer oturumId) {
        return ResponseEntity.ok(yoklamaService.oturumSil(oturumId));
    }

    // 8. Oturuma Tekli Yoklama Ekle [POST /api/sessions/{oturumId}/scan]
    @PostMapping("/sessions/{oturumId}/scan")
    public ResponseEntity<Map<String, Object>> scanToSession(
            @PathVariable Integer oturumId,
            @RequestBody Map<String, Object> requestData) {
        String ogrenciNo = IstekAraclari.zorunluMetin(requestData, "ogrenciNo");
        OffsetDateTime zaman = IstekAraclari.opsiyonelZaman(requestData.get("zaman"), "zaman");
        String kaynak = IstekAraclari.opsiyonelMetin(requestData, "kaynak");

        return ResponseEntity.ok(yoklamaService.oturumaYoklamaAl(oturumId, ogrenciNo, zaman, kaynak != null ? kaynak : "CANLI"));
    }

    // 9. Oturuma Toplu Yoklama Ekle (Mobil SQLite Senkronizasyonu) [POST /api/sessions/{oturumId}/bulk_scan]
    @PostMapping("/sessions/{oturumId}/bulk_scan")
    public ResponseEntity<Map<String, Object>> bulkScanToSession(
            @PathVariable Integer oturumId,
            @RequestBody Map<String, Object> requestData) {
        List<TopluYoklamaKalemi> kalemler = IstekAraclari.topluYoklamaKalemleriniOku(requestData);
        return ResponseEntity.ok(yoklamaService.oturumaTopluYoklamaAl(oturumId, kalemler));
    }

    // 10. Oturumdaki Yoklama Kayıtlarını Listele [GET /api/sessions/{oturumId}/attendance]
    @GetMapping("/sessions/{oturumId}/attendance")
    public ResponseEntity<List<Map<String, Object>>> getSessionAttendance(@PathVariable Integer oturumId) {
        return ResponseEntity.ok(yoklamaService.oturumYoklamasiniFormatliGetir(oturumId));
    }

    // 11. Oturum Gelenler / Gelmeyenler Raporu [GET /api/sessions/{oturumId}/status]
    @GetMapping("/sessions/{oturumId}/status")
    public ResponseEntity<Map<String, Object>> getSessionStatus(@PathVariable Integer oturumId) {
        return ResponseEntity.ok(yoklamaService.oturumDurumRaporuGetir(oturumId));
    }
}
