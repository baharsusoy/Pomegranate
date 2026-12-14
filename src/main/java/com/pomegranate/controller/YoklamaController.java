package com.pomegranate.controller;

import com.pomegranate.dto.TopluYoklamaKalemi;
import com.pomegranate.entity.Ogrenci;
import com.pomegranate.service.YoklamaService;
import com.pomegranate.util.IstekAraclari;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.ContentDisposition;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.LinkedHashMap;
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

    // 1. Yeni Ders Ekle (Token'daki hocaya otomatik bağlar; ADMIN hocaId veya sahipsiz verebilir) [POST /api/courses]
    @PostMapping("/courses")
    public ResponseEntity<Map<String, Object>> addCourse(@RequestBody Map<String, Object> requestData) {
        String dersKodu = IstekAraclari.zorunluMetin(requestData, "dersKodu");
        String dersAdi = IstekAraclari.zorunluMetin(requestData, "dersAdi");
        Integer opsiyonelHocaId = IstekAraclari.opsiyonelInt(requestData, "hocaId");
        boolean sahipsiz = IstekAraclari.opsiyonelBoolean(requestData, "sahipsiz", false);

        Map<String, Object> kaydedilen = yoklamaService.dersEkle(dersKodu, dersAdi, opsiyonelHocaId, sahipsiz);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("data", kaydedilen);
        return ResponseEntity.ok(response);
    }

    // 2. Dersleri Listele (HOCA sadece kendi derslerini, ADMIN tüm dersleri görür) [GET /api/courses]
    @GetMapping("/courses")
    public ResponseEntity<List<Map<String, Object>>> getAllCourses() {
        return ResponseEntity.ok(yoklamaService.tumDersleriYetkiyeGoreGetir());
    }

    // Boşta (hoca_id IS NULL) Bir Dersi Sonradan Üzerine Al [POST /api/courses/{dersId}/claim]
    @PostMapping("/courses/{dersId}/claim")
    public ResponseEntity<Map<String, Object>> claimCourse(@PathVariable Integer dersId) {
        return ResponseEntity.ok(yoklamaService.dersSahiplen(dersId));
    }

    // 3. Ders Sil [DELETE /api/courses/{dersId}]
    @DeleteMapping("/courses/{dersId}")
    public ResponseEntity<Map<String, Object>> deleteCourse(@PathVariable Integer dersId) {
        return ResponseEntity.ok(yoklamaService.dersSil(dersId));
    }

    // Ders İstatistikleri [GET /api/courses/{dersId}/stats]
    @GetMapping("/courses/{dersId}/stats")
    public ResponseEntity<Map<String, Object>> getCourseStats(@PathVariable Integer dersId) {
        return ResponseEntity.ok(yoklamaService.dersIstatistikleriGetir(dersId));
    }

    // Ders Oturum Bazlı CSV Raporu İndir [GET /api/courses/{dersId}/report.csv]
    @GetMapping("/courses/{dersId}/report.csv")
    public ResponseEntity<byte[]> exportCourseReportCsv(@PathVariable Integer dersId) {
        YoklamaService.CsvRaporSonucu csv = yoklamaService.dersRaporCsvOlustur(dersId);

        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(new MediaType("text", "csv", StandardCharsets.UTF_8));
        headers.setContentDisposition(ContentDisposition.attachment()
                .filename(csv.dosyaAdi(), StandardCharsets.UTF_8)
                .build());
        return ResponseEntity.ok()
                .headers(headers)
                .body(csv.icerik());
    }

    // ==================== DERSE ÖĞRENCİ ATAMA ENDPOINT'LERİ ====================

    // Derse Öğrenci Kaydet [POST /api/courses/{dersId}/students]
    @PostMapping("/courses/{dersId}/students")
    public ResponseEntity<Map<String, Object>> enrollStudentToCourse(
            @PathVariable Integer dersId,
            @RequestBody Map<String, Object> requestData) {
        String ogrenciNo = IstekAraclari.zorunluMetin(requestData, "ogrenciNo");
        Map<String, Object> kayit = yoklamaService.derseOgrenciKaydet(dersId, ogrenciNo);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("message", "Öğrenci derse başarıyla kaydedildi.");
        response.put("data", kayit);
        return ResponseEntity.ok(response);
    }

    // Derse Toplu Öğrenci Kaydet [POST /api/courses/{dersId}/students/bulk]
    @PostMapping("/courses/{dersId}/students/bulk")
    public ResponseEntity<Map<String, Object>> bulkEnrollStudentsToCourse(
            @PathVariable Integer dersId,
            @RequestBody Map<String, Object> requestData) {
        IstekAraclari.govdeKontrol(requestData);
        boolean tumOgrenciler = IstekAraclari.opsiyonelBoolean(requestData, "tumOgrenciler", false);
        List<String> ogrenciNoListesi = IstekAraclari.metinListesi(requestData, "ogrenciNoListesi", false);
        return ResponseEntity.ok(yoklamaService.derseTopluOgrenciKaydet(dersId, ogrenciNoListesi, tumOgrenciler));
    }

    // Dersten Öğrenci Çıkar [DELETE /api/courses/{dersId}/students/{ogrenciNo}]
    @DeleteMapping("/courses/{dersId}/students/{ogrenciNo}")
    public ResponseEntity<Map<String, Object>> removeStudentFromCourse(
            @PathVariable Integer dersId,
            @PathVariable String ogrenciNo) {
        yoklamaService.derstenOgrenciCikar(dersId, ogrenciNo);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("message", "Öğrenci dersten çıkarıldı (geçmiş oturum yoklamaları korundu).");
        return ResponseEntity.ok(response);
    }

    // Derse Kayıtlı Öğrencileri Listele (Yüz verisi olmadan hafif) [GET /api/courses/{dersId}/students]
    @GetMapping("/courses/{dersId}/students")
    public ResponseEntity<List<Map<String, Object>>> getCourseStudents(@PathVariable Integer dersId) {
        return ResponseEntity.ok(yoklamaService.derseKayitliOgrencileriGetir(dersId));
    }

    // Derse Kayıtlı OLMAYAN Öğrencileri Listele [GET /api/courses/{dersId}/students/available]
    @GetMapping("/courses/{dersId}/students/available")
    public ResponseEntity<List<Map<String, Object>>> getAvailableStudentsForCourse(@PathVariable Integer dersId) {
        return ResponseEntity.ok(yoklamaService.derseKayitsizOgrencileriGetir(dersId));
    }

    // Kiosk İçin Derse Kayıtlı Öğrencileri Yüz Vektörleriyle Getir [GET /api/courses/{dersId}/students/faces]
    @GetMapping("/courses/{dersId}/students/faces")
    public ResponseEntity<List<Ogrenci>> getCourseStudentFaces(
            @PathVariable Integer dersId,
            @RequestParam(defaultValue = "true") boolean bossaTumOgrenciler) {
        return ResponseEntity.ok(yoklamaService.derseKayitliOgrencileriYuzVerisiyleGetir(dersId, bossaTumOgrenciler));
    }

    // ==================== ÖĞRENCİ ENDPOINT'LERİ ====================

    // 4. Öğrenci Kayıt / Yüz Tanımlama [POST /api/students/enroll]
    @PostMapping("/students/enroll")
    public ResponseEntity<Map<String, Object>> enrollStudent(@RequestBody Map<String, Object> requestData) {
        String adSoyad = IstekAraclari.zorunluMetin(requestData, "adSoyad");
        String ogrenciNo = IstekAraclari.zorunluMetin(requestData, "ogrenciNo");
        String yuzVeri = IstekAraclari.opsiyonelMetin(requestData, "yuzFotoBase64");

        Ogrenci kaydedilen = yoklamaService.ogrenciKaydet(ogrenciNo, adSoyad, yuzVeri);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("message", "Sisteme başarıyla kaydedildi: " + kaydedilen.getOgrenciAdSoyad());
        response.put("data", kaydedilen);
        return ResponseEntity.ok(response);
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
    public ResponseEntity<Ogrenci> getStudentByNo(@PathVariable String ogrenciNo) {
        return ResponseEntity.ok(yoklamaService.ogrenciGetirByNo(ogrenciNo));
    }

    // Öğrencinin Kayıtlı Olduğu Dersleri Getir (HOCA sadece kendi derslerini görür) [GET /api/students/{ogrenciNo}/courses]
    @GetMapping("/students/{ogrenciNo}/courses")
    public ResponseEntity<List<Map<String, Object>>> getStudentCourses(@PathVariable String ogrenciNo) {
        return ResponseEntity.ok(yoklamaService.ogrencininDersleriniGetir(ogrenciNo));
    }

    // 7. Öğrenci Bilgisi veya Yüz Verisi Güncelle [PUT /api/students/{ogrenciNo}]
    @PutMapping("/students/{ogrenciNo}")
    public ResponseEntity<Map<String, Object>> updateStudent(
            @PathVariable String ogrenciNo,
            @RequestBody Map<String, Object> requestData) {
        IstekAraclari.govdeKontrol(requestData);
        String yeniAdSoyad = IstekAraclari.opsiyonelMetin(requestData, "adSoyad");
        String yeniYuzVeri = IstekAraclari.opsiyonelMetin(requestData, "yuzFotoBase64");

        Ogrenci guncellenen = yoklamaService.ogrenciGuncelle(ogrenciNo, yeniAdSoyad, yeniYuzVeri);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("data", guncellenen);
        return ResponseEntity.ok(response);
    }

    // 8. Öğrenci Sil (Yalnızca ADMIN) [DELETE /api/students/{ogrenciId}]
    @DeleteMapping("/students/{ogrenciId}")
    public ResponseEntity<Map<String, Object>> deleteStudent(@PathVariable Integer ogrenciId) {
        yoklamaService.ogrenciSil(ogrenciId);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("message", "Öğrenci silindi.");
        return ResponseEntity.ok(response);
    }

    // Öğrenci Numarası İle Güvenli Silme (Yalnızca ADMIN) [DELETE /api/students/by-no/{ogrenciNo}]
    @DeleteMapping("/students/by-no/{ogrenciNo}")
    public ResponseEntity<Map<String, Object>> deleteStudentByNo(@PathVariable String ogrenciNo) {
        yoklamaService.ogrenciSilByNo(ogrenciNo);

        Map<String, Object> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("message", "Öğrenci silindi: " + ogrenciNo);
        return ResponseEntity.ok(response);
    }

    // ==================== YOKLAMA ENDPOINT'LERİ ====================

    // 9. Canlı Kamera Yoklama Okuma [POST /api/attendance/scan]
    @PostMapping("/attendance/scan")
    public ResponseEntity<Map<String, Object>> scanAttendance(@RequestBody Map<String, Object> requestData) {
        Integer dersId = IstekAraclari.zorunluInt(requestData, "dersId");
        String ogrenciNo = IstekAraclari.zorunluMetin(requestData, "ogrenciNo");
        OffsetDateTime zaman = IstekAraclari.opsiyonelZaman(requestData.get("zaman"), "zaman");

        return ResponseEntity.ok(yoklamaService.dersIcinYoklamaAlDetayli(dersId, ogrenciNo, zaman));
    }

    // Mobil SQLite Toplu Yoklama Kaydetme [POST /api/attendance/bulk_scan]
    @PostMapping("/attendance/bulk_scan")
    public ResponseEntity<Map<String, Object>> bulkScanAttendance(@RequestBody Map<String, Object> requestData) {
        Integer dersId = IstekAraclari.zorunluInt(requestData, "dersId");
        List<TopluYoklamaKalemi> kalemler = IstekAraclari.topluYoklamaKalemleriniOku(requestData);

        return ResponseEntity.ok(yoklamaService.dersIcinTopluYoklamaAlDetayli(dersId, kalemler));
    }

    // Derse Kayıtlı Öğrenciler İçin Tarih Bazlı Gelenler / Gelmeyenler Raporu [GET /api/attendance/{dersId}/status]
    @GetMapping("/attendance/{dersId}/status")
    public ResponseEntity<Map<String, Object>> getAttendanceStatus(
            @PathVariable Integer dersId,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate tarih) {
        return ResponseEntity.ok(yoklamaService.yoklamaDurumRaporuGetir(dersId, tarih));
    }

    // 10. Dersin Bugünkü Yoklama Listesini Getir [GET /api/attendance/{dersId}]
    @GetMapping("/attendance/{dersId}")
    public ResponseEntity<List<Map<String, Object>>> getTodayAttendance(@PathVariable Integer dersId) {
        return ResponseEntity.ok(yoklamaService.gununYoklamasiniFormatliGetir(dersId));
    }

    // 11. Dersin Belirli Bir Tarihteki Yoklamasını Getir [GET /api/attendance/{dersId}/date?tarih=2026-10-17]
    @GetMapping("/attendance/{dersId}/date")
    public ResponseEntity<List<Map<String, Object>>> getAttendanceByDate(
            @PathVariable Integer dersId,
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate tarih) {
        return ResponseEntity.ok(yoklamaService.tariheGoreYoklamaFormatliGetir(dersId, tarih));
    }

    // 12. Dersin Tüm Yoklama Geçmişini Getir [GET /api/attendance/course/{dersId}/all]
    @GetMapping("/attendance/course/{dersId}/all")
    public ResponseEntity<List<Map<String, Object>>> getAllCourseAttendance(@PathVariable Integer dersId) {
        return ResponseEntity.ok(yoklamaService.dersinTumYoklamalariniFormatliGetir(dersId));
    }

    // 13. Bir Öğrencinin Katıldığı Yoklamaları Getir (HOCA sadece kendi derslerindekini görür) [GET /api/attendance/student/{ogrenciNo}]
    @GetMapping("/attendance/student/{ogrenciNo}")
    public ResponseEntity<List<Map<String, Object>>> getStudentAttendanceHistory(@PathVariable String ogrenciNo) {
        return ResponseEntity.ok(yoklamaService.ogrencininYoklamaGecmisiniFormatliGetir(ogrenciNo));
    }

    // 14. Hatalı Yoklama Kaydını Sil [DELETE /api/attendance/{yoklamaId}]
    @DeleteMapping("/attendance/{yoklamaId}")
    public ResponseEntity<Map<String, String>> deleteAttendance(@PathVariable Integer yoklamaId) {
        yoklamaService.yoklamaSil(yoklamaId);

        Map<String, String> response = new LinkedHashMap<>();
        response.put("status", "success");
        response.put("message", "Yoklama kaydı silindi.");
        return ResponseEntity.ok(response);
    }
}
