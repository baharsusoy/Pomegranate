package com.pomegranate.controller;

import com.pomegranate.service.AuthVeProfilServisi;
import com.pomegranate.util.IstekAraclari;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.List;
import java.util.Map;

@RestController
@RequestMapping("/api")
@CrossOrigin(origins = "*")
public class AuthVeProfilController {

    private final AuthVeProfilServisi authVeProfilServisi;

    public AuthVeProfilController(AuthVeProfilServisi authVeProfilServisi) {
        this.authVeProfilServisi = authVeProfilServisi;
    }

    // ==================== KİMLİK DOĞRULAMA & KAYIT (PUBLIC) ====================

    // 1. Kayıt Ekranı İçin Sahipsiz (Boşta) Dersleri Listele [GET /api/auth/available-courses]
    @GetMapping("/auth/available-courses")
    public ResponseEntity<List<Map<String, Object>>> getAvailableCourses() {
        return ResponseEntity.ok(authVeProfilServisi.bostaDersleriGetir());
    }

    // 2. Öğretmen Kaydı ve Atomik Ders Seçimi [POST /api/auth/register]
    @PostMapping("/auth/register")
    public ResponseEntity<Map<String, Object>> register(@RequestBody Map<String, Object> requestData) {
        IstekAraclari.govdeKontrol(requestData);
        String adSoyad = IstekAraclari.zorunluMetin(requestData, "adSoyad");
        String kullaniciAdi = IstekAraclari.zorunluMetin(requestData, "kullaniciAdi");
        String sifre = requestData.get("sifre") != null ? String.valueOf(requestData.get("sifre")) : null;
        String email = IstekAraclari.opsiyonelMetin(requestData, "email");
        List<Integer> dersIdListesi = IstekAraclari.opsiyonelIntListesi(requestData, "dersIdListesi");

        return ResponseEntity.ok(authVeProfilServisi.kayitOl(adSoyad, kullaniciAdi, sifre, email, dersIdListesi));
    }

    // 3. Öğretmen / Admin Giriş [POST /api/auth/login]
    @PostMapping("/auth/login")
    public ResponseEntity<Map<String, Object>> login(@RequestBody Map<String, Object> requestData) {
        IstekAraclari.govdeKontrol(requestData);
        String kullaniciAdi = IstekAraclari.zorunluMetin(requestData, "kullaniciAdi");
        String sifre = requestData.get("sifre") != null ? String.valueOf(requestData.get("sifre")) : null;

        return ResponseEntity.ok(authVeProfilServisi.girisYap(kullaniciAdi, sifre));
    }

    // ==================== ÖĞRETMEN PROFİLİ (TOKEN ZORUNLU) ====================

    // 4. Giriş Yapan Öğretmenin Profil Bilgileri [GET /api/auth/me ve GET /api/profile]
    @GetMapping({"/auth/me", "/profile"})
    public ResponseEntity<Map<String, Object>> getMyProfile() {
        return ResponseEntity.ok(authVeProfilServisi.kendiProfiliniGetir());
    }

    // 5. Kendi Profil Bilgilerini Güncelle [PUT /api/profile]
    @PutMapping("/profile")
    public ResponseEntity<Map<String, Object>> updateMyProfile(@RequestBody Map<String, Object> requestData) {
        IstekAraclari.govdeKontrol(requestData);
        String yeniAdSoyad = IstekAraclari.opsiyonelMetin(requestData, "adSoyad");
        boolean emailGonderildi = requestData.containsKey("email");
        String yeniEmail = IstekAraclari.opsiyonelMetin(requestData, "email");

        return ResponseEntity.ok(authVeProfilServisi.profilGuncelle(yeniAdSoyad, yeniEmail, emailGonderildi));
    }

    // 6. Şifre Değiştir [PUT /api/profile/password]
    @PutMapping("/profile/password")
    public ResponseEntity<Map<String, Object>> changeMyPassword(@RequestBody Map<String, Object> requestData) {
        IstekAraclari.govdeKontrol(requestData);
        String mevcutSifre = requestData.get("mevcutSifre") != null ? String.valueOf(requestData.get("mevcutSifre")) : null;
        String yeniSifre = requestData.get("yeniSifre") != null ? String.valueOf(requestData.get("yeniSifre")) : null;

        return ResponseEntity.ok(authVeProfilServisi.sifreDegistir(mevcutSifre, yeniSifre));
    }

    // ==================== ADMIN YÖNETİM UÇ NOKTALARI (YALNIZCA ADMIN) ====================

    // 7. Tüm Öğretmenleri Listele [GET /api/admin/hocalar]
    @GetMapping("/admin/hocalar")
    public ResponseEntity<List<Map<String, Object>>> getAllTeachers() {
        return ResponseEntity.ok(authVeProfilServisi.tumHocalariGetir());
    }

    // 8. Admin Tarafından Öğretmen / Admin Hesabı Oluştur [POST /api/admin/hocalar]
    @PostMapping("/admin/hocalar")
    public ResponseEntity<Map<String, Object>> createTeacherByAdmin(@RequestBody Map<String, Object> requestData) {
        IstekAraclari.govdeKontrol(requestData);
        String adSoyad = IstekAraclari.zorunluMetin(requestData, "adSoyad");
        String kullaniciAdi = IstekAraclari.zorunluMetin(requestData, "kullaniciAdi");
        String sifre = requestData.get("sifre") != null ? String.valueOf(requestData.get("sifre")) : null;
        String email = IstekAraclari.opsiyonelMetin(requestData, "email");
        String rol = IstekAraclari.opsiyonelMetin(requestData, "rol");
        List<Integer> dersIdListesi = IstekAraclari.opsiyonelIntListesi(requestData, "dersIdListesi");

        return ResponseEntity.ok(authVeProfilServisi.adminHocaOlustur(adSoyad, kullaniciAdi, sifre, email, rol, dersIdListesi));
    }

    // 9. Öğretmen Hesabını Aktif / Pasif Yap [PATCH /api/admin/hocalar/{hocaId}/status]
    @RequestMapping(value = "/admin/hocalar/{hocaId}/status", method = {RequestMethod.PATCH, RequestMethod.PUT, RequestMethod.POST})
    public ResponseEntity<Map<String, Object>> updateTeacherStatus(
            @PathVariable Integer hocaId,
            @RequestBody Map<String, Object> requestData) {
        IstekAraclari.govdeKontrol(requestData);
        if (!requestData.containsKey("aktif") || requestData.get("aktif") == null) {
            throw new com.pomegranate.exception.GecersizIstekException("'aktif' (true/false) alanı zorunludur.");
        }
        boolean aktif = IstekAraclari.opsiyonelBoolean(requestData, "aktif", true);
        return ResponseEntity.ok(authVeProfilServisi.adminHocaAktiflikGuncelle(hocaId, aktif));
    }

    // 10. Dersin Öğretmenini Değiştir veya Dersi Boşa Çıkar (hocaId: null) [PATCH /api/admin/courses/{dersId}/hoca]
    @RequestMapping(value = "/admin/courses/{dersId}/hoca", method = {RequestMethod.PATCH, RequestMethod.PUT, RequestMethod.POST})
    public ResponseEntity<Map<String, Object>> assignCourseTeacher(
            @PathVariable Integer dersId,
            @RequestBody Map<String, Object> requestData) {
        IstekAraclari.govdeKontrol(requestData);
        Integer yeniHocaId = IstekAraclari.opsiyonelInt(requestData, "hocaId");
        return ResponseEntity.ok(authVeProfilServisi.adminDersHocasiDegistir(dersId, yeniHocaId));
    }
}
