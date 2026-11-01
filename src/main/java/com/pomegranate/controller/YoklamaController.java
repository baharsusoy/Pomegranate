package com.pomegranate.controller;

import com.pomegranate.entity.Ders;
import com.pomegranate.entity.DersOgrenci;
import com.pomegranate.entity.Ogrenci;
import com.pomegranate.entity.Yoklama;
import com.pomegranate.service.YoklamaService;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api")
@CrossOrigin(origins = "*")
public class YoklamaController {

    private final YoklamaService yoklamaService;

    public YoklamaController(YoklamaService yoklamaService) {
        this.yoklamaService = yoklamaService;
    }

    // ==================== DERS ENDPOINT'LERİ ====================

    // 1. Yeni Ders Ekle [POST /api/courses]
    @PostMapping("/courses")
    public ResponseEntity<Map<String, Object>> addCourse(@RequestBody Map<String, String> requestData) {
        Map<String, Object> response = new HashMap<>();
        try {
            String dersKodu = requestData.get("dersKodu");
            String dersAdi = requestData.get("dersAdi");
            Ders kaydedilen = yoklamaService.dersEkle(dersKodu, dersAdi);

            response.put("status", "success");
            response.put("data", kaydedilen);
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }

    // 2. Tüm Dersleri Listele [GET /api/courses]
    @GetMapping("/courses")
    public ResponseEntity<List<Ders>> getAllCourses() {
        return ResponseEntity.ok(yoklamaService.tumDersleriGetir());
    }

    // 3. Ders Sil [DELETE /api/courses/{dersId}]
    @DeleteMapping("/courses/{dersId}")
    public ResponseEntity<Map<String, String>> deleteCourse(@PathVariable Integer dersId) {
        Map<String, String> response = new HashMap<>();
        try {
            yoklamaService.dersSil(dersId);
            response.put("status", "success");
            response.put("message", "Ders başarıyla silindi.");
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }

    // Derse Öğrenci Kaydet [POST /api/courses/{dersId}/students]
    @PostMapping("/courses/{dersId}/students")
    public ResponseEntity<Map<String, Object>> enrollStudentToCourse(
            @PathVariable Integer dersId,
            @RequestBody Map<String, String> requestData) {
        Map<String, Object> response = new HashMap<>();
        try {
            String ogrenciNo = requestData.get("ogrenciNo");
            DersOgrenci kayit = yoklamaService.derseOgrenciKaydet(dersId, ogrenciNo);

            response.put("status", "success");
            response.put("message", "Öğrenci derse başarıyla kaydedildi.");
            response.put("data", kayit);
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }

    // Dersten Öğrenci Çıkar [DELETE /api/courses/{dersId}/students/{ogrenciNo}]
    @DeleteMapping("/courses/{dersId}/students/{ogrenciNo}")
    public ResponseEntity<Map<String, String>> removeStudentFromCourse(
            @PathVariable Integer dersId,
            @PathVariable String ogrenciNo) {
        Map<String, String> response = new HashMap<>();
        try {
            yoklamaService.derstenOgrenciCikar(dersId, ogrenciNo);
            response.put("status", "success");
            response.put("message", "Öğrenci dersten çıkarıldı.");
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }

    // Derse Kayıtlı Öğrencileri Listele [GET /api/courses/{dersId}/students]
    @GetMapping("/courses/{dersId}/students")
    public ResponseEntity<?> getCourseStudents(@PathVariable Integer dersId) {
        try {
            return ResponseEntity.ok(yoklamaService.derseKayitliOgrencileriGetir(dersId));
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(Map.of("status", "error", "message", e.getMessage()));
        }
    }

    // ==================== ÖĞRENCİ ENDPOINT'LERİ ====================

    // 4. Öğrenci Kayıt / Yüz Tanımlama [POST /api/students/enroll]
    @PostMapping("/students/enroll")
    public ResponseEntity<Map<String, Object>> enrollStudent(@RequestBody Map<String, Object> requestData) {
        Map<String, Object> response = new HashMap<>();
        try {
            String adSoyad = (String) requestData.get("adSoyad");
            String ogrenciNo = (String) requestData.get("ogrenciNo");
            String yuzVeri = (String) requestData.get("yuzFotoBase64");

            Ogrenci kaydedilen = yoklamaService.ogrenciKaydet(ogrenciNo, adSoyad, yuzVeri);

            response.put("status", "success");
            response.put("message", "Sisteme başarıyla kaydedildi: " + kaydedilen.getOgrenciAdSoyad());
            response.put("data", kaydedilen);
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }

    // 5. Tüm Öğrencileri ve Yüz Verilerini Getir [GET /api/students]
    @GetMapping("/students")
    public ResponseEntity<List<Ogrenci>> getAllStudents() {
        return ResponseEntity.ok(yoklamaService.tumOgrencileriGetir());
    }

    // Yüz Vektörü Olmadan Hızlı Öğrenci Listesi Getir [GET /api/students/light]
    @GetMapping("/students/light")
    public ResponseEntity<List<Map<String, Object>>> getAllStudentsLight() {
        return ResponseEntity.ok(yoklamaService.tumOgrencileriHafifGetir());
    }

    // 6. Öğrenci Numarasına Göre Tek Öğrenci Getir [GET /api/students/{ogrenciNo}]
    @GetMapping("/students/{ogrenciNo}")
    public ResponseEntity<?> getStudentByNo(@PathVariable String ogrenciNo) {
        try {
            return ResponseEntity.ok(yoklamaService.ogrenciGetirByNo(ogrenciNo));
        } catch (Exception e) {
            return ResponseEntity.badRequest().body(Map.of("status", "error", "message", e.getMessage()));
        }
    }

    // 7. Öğrenci Bilgisi veya Yüz Verisi Güncelle [PUT /api/students/{ogrenciNo}]
    @PutMapping("/students/{ogrenciNo}")
    public ResponseEntity<Map<String, Object>> updateStudent(@PathVariable String ogrenciNo, @RequestBody Map<String, String> requestData) {
        Map<String, Object> response = new HashMap<>();
        try {
            String yeniAdSoyad = requestData.get("adSoyad");
            String yeniYuzVeri = requestData.get("yuzFotoBase64");

            Ogrenci guncellenen = yoklamaService.ogrenciGuncelle(ogrenciNo, yeniAdSoyad, yeniYuzVeri);
            response.put("status", "success");
            response.put("data", guncellenen);
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }

    // 8. Öğrenci Sil [DELETE /api/students/{ogrenciId}]
    @DeleteMapping("/students/{ogrenciId}")
    public ResponseEntity<Map<String, String>> deleteStudent(@PathVariable Integer ogrenciId) {
        Map<String, String> response = new HashMap<>();
        try {
            yoklamaService.ogrenciSil(ogrenciId);
            response.put("status", "success");
            response.put("message", "Öğrenci silindi.");
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }

    // ==================== YOKLAMA ENDPOINT'LERİ ====================

    // 9. Canlı Kamera Yoklama Okuma [POST /api/attendance/scan]
    @PostMapping("/attendance/scan")
    public ResponseEntity<Map<String, Object>> scanAttendance(@RequestBody Map<String, Object> requestData) {
        Map<String, Object> response = new HashMap<>();
        try {
            Integer dersId = (Integer) requestData.get("dersId");
            String ogrenciNo = (String) requestData.get("ogrenciNo");

            String sonuc = yoklamaService.yoklamaAl(dersId, ogrenciNo);

            if ("IGNORED".equals(sonuc)) {
                response.put("status", "ignored");
                response.put("message", "Öğrenci bugün bu derste zaten yoklama verdi.");
            } else {
                Ogrenci ogr = yoklamaService.ogrenciGetirByNo(ogrenciNo);
                response.put("status", "success");
                response.put("message", "Yoklama başarıyla eklendi.");
                response.put("studentNo", ogrenciNo);
                response.put("studentName", ogr.getOgrenciAdSoyad());
            }
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }

    // Mobil SQLite Toplu Yoklama Kaydetme [POST /api/attendance/bulk_scan]
    @PostMapping("/attendance/bulk_scan")
    @SuppressWarnings("unchecked")
    public ResponseEntity<Map<String, Object>> bulkScanAttendance(@RequestBody Map<String, Object> requestData) {
        Map<String, Object> response = new HashMap<>();
        try {
            Integer dersId = (Integer) requestData.get("dersId");
            List<String> ogrenciNoListesi = (List<String>) requestData.get("ogrenciNoListesi");

            int eklenenSayisi = yoklamaService.topluYoklamaAl(dersId, ogrenciNoListesi);

            response.put("status", "success");
            response.put("eklenenSayisi", eklenenSayisi);
            response.put("addedCount", eklenenSayisi);
            response.put("message", eklenenSayisi + " öğrencinin yoklaması başarıyla eklendi.");
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }

    // Derse Kayıtlı Öğrenciler İçin Gelenler / Gelmeyenler Raporu [GET /api/attendance/{dersId}/status]
    @GetMapping("/attendance/{dersId}/status")
    public ResponseEntity<Map<String, Object>> getAttendanceStatus(
            @PathVariable Integer dersId,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate tarih) {
        try {
            Map<String, Object> rapor = yoklamaService.yoklamaDurumRaporuGetir(dersId, tarih);
            return ResponseEntity.ok(rapor);
        } catch (Exception e) {
            Map<String, Object> errorResponse = new HashMap<>();
            errorResponse.put("status", "error");
            errorResponse.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(errorResponse);
        }
    }

    // 10. Dersin Bugünkü Yoklama Listesini Getir [GET /api/attendance/{dersId}]
    @GetMapping("/attendance/{dersId}")
    public ResponseEntity<List<Map<String, Object>>> getTodayAttendance(@PathVariable Integer dersId) {
        return ResponseEntity.ok(formatYoklamaListesi(yoklamaService.gununYoklamasiniGetir(dersId)));
    }

    // 11. Dersin Belirli Bir Tarihteki Yoklamasını Getir [GET /api/attendance/{dersId}/date?tarih=2026-10-17]
    @GetMapping("/attendance/{dersId}/date")
    public ResponseEntity<List<Map<String, Object>>> getAttendanceByDate(
            @PathVariable Integer dersId,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate tarih) {
        return ResponseEntity.ok(formatYoklamaListesi(yoklamaService.tariheGoreYoklamaGetir(dersId, tarih)));
    }

    // 12. Dersin Tüm Yoklama Geçmişini Getir [GET /api/attendance/course/{dersId}/all]
    @GetMapping("/attendance/course/{dersId}/all")
    public ResponseEntity<List<Map<String, Object>>> getAllCourseAttendance(@PathVariable Integer dersId) {
        return ResponseEntity.ok(formatYoklamaListesi(yoklamaService.dersinTumYoklamalariniGetir(dersId)));
    }

    // 13. Bir Öğrencinin Katıldığı Tüm Yoklamaları Getir [GET /api/attendance/student/{ogrenciNo}]
    @GetMapping("/attendance/student/{ogrenciNo}")
    public ResponseEntity<List<Map<String, Object>>> getStudentAttendanceHistory(@PathVariable String ogrenciNo) {
        return ResponseEntity.ok(formatYoklamaListesi(yoklamaService.ogrencininYoklamaGecmisiniGetir(ogrenciNo)));
    }

    // 14. Hatalı Yoklama Kaydını Sil [DELETE /api/attendance/{yoklamaId}]
    @DeleteMapping("/attendance/{yoklamaId}")
    public ResponseEntity<Map<String, String>> deleteAttendance(@PathVariable Integer yoklamaId) {
        Map<String, String> response = new HashMap<>();
        try {
            yoklamaService.yoklamaSil(yoklamaId);
            response.put("status", "success");
            response.put("message", "Yoklama kaydı silindi.");
            return ResponseEntity.ok(response);
        } catch (Exception e) {
            response.put("status", "error");
            response.put("message", e.getMessage());
            return ResponseEntity.badRequest().body(response);
        }
    }

    // --- Yardımcı Metot: Yoklama verisini JSON için sadeleştirir ---
    private List<Map<String, Object>> formatYoklamaListesi(List<Yoklama> yoklamalar) {
        List<Map<String, Object>> temizListe = new ArrayList<>();
        for (Yoklama y : yoklamalar) {
            Map<String, Object> kayit = new HashMap<>();
            kayit.put("yoklamaId", y.getYoklamaId());
            kayit.put("ogrenciId", y.getOgrenci().getOgrenciId());
            kayit.put("ogrenciNo", y.getOgrenci().getOgrenciNo());
            kayit.put("adSoyad", y.getOgrenci().getOgrenciAdSoyad());
            kayit.put("dersId", y.getDers().getDersId());
            kayit.put("dersKodu", y.getDers().getDersKodu());
            kayit.put("dersAdi", y.getDers().getDersAdi());
            kayit.put("tarih", y.getTarih().toString());
            temizListe.add(kayit);
        }
        return temizListe;
    }
}
