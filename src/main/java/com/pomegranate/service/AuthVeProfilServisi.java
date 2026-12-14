package com.pomegranate.service;

import com.pomegranate.entity.Ders;
import com.pomegranate.entity.Hoca;
import com.pomegranate.entity.HocaRol;
import com.pomegranate.exception.CakismaException;
import com.pomegranate.exception.GecersizIstekException;
import com.pomegranate.exception.KayitBulunamadiException;
import com.pomegranate.exception.KimlikDogrulamaException;
import com.pomegranate.repository.DersRepository;
import com.pomegranate.repository.HocaRepository;
import com.pomegranate.security.AktifKullanici;
import com.pomegranate.security.JwtServisi;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.util.*;

@Service
@Transactional(readOnly = true)
public class AuthVeProfilServisi {

    public static final ZoneId ISTANBUL_ZONE = ZoneId.of("Europe/Istanbul");

    private final HocaRepository hocaRepository;
    private final DersRepository dersRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtServisi jwtServisi;
    private final YetkiServisi yetkiServisi;

    public AuthVeProfilServisi(HocaRepository hocaRepository,
                               DersRepository dersRepository,
                               PasswordEncoder passwordEncoder,
                               JwtServisi jwtServisi,
                               YetkiServisi yetkiServisi) {
        this.hocaRepository = hocaRepository;
        this.dersRepository = dersRepository;
        this.passwordEncoder = passwordEncoder;
        this.jwtServisi = jwtServisi;
        this.yetkiServisi = yetkiServisi;
    }

    /**
     * Kayıt ekranı için henüz hiçbir hocaya atanmamış (hoca_id IS NULL) dersleri hafif alanlarla döner.
     */
    public List<Map<String, Object>> bostaDersleriGetir() {
        List<Ders> sahipsizler = dersRepository.findSahipsizDersler();
        List<Map<String, Object>> liste = new ArrayList<>(sahipsizler.size());
        for (Ders d : sahipsizler) {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("dersId", d.getDersId());
            m.put("dersKodu", d.getDersKodu());
            m.put("dersAdi", d.getDersAdi());
            liste.add(m);
        }
        return liste;
    }

    /**
     * Yeni öğretmen kaydı ve seçilen sahipsiz derslerin atomik olarak hocaya bağlanması.
     * Herhangi bir ders bulunamazsa (404) veya başka bir hoca tarafından alınmışsa (409) tüm kayıt geri alınır.
     */
    @Transactional
    public Map<String, Object> kayitOl(String adSoyad,
                                       String kullaniciAdi,
                                       String sifre,
                                       String email,
                                       List<Integer> dersIdListesi) {
        String temizAdSoyad = adSoyadDogrula(adSoyad);
        String temizKullaniciAdi = kullaniciAdiDogrula(kullaniciAdi);
        sifreDogrula(sifre);
        String temizEmail = emailDogrula(email);

        if (hocaRepository.existsByKullaniciAdiIgnoreCase(temizKullaniciAdi)) {
            throw new CakismaException("Bu kullanıcı adı zaten kullanılıyor: " + temizKullaniciAdi);
        }

        OffsetDateTime simdi = OffsetDateTime.now(ISTANBUL_ZONE);
        Hoca yeniHoca = new Hoca();
        yeniHoca.setAdSoyad(temizAdSoyad);
        yeniHoca.setKullaniciAdi(temizKullaniciAdi);
        yeniHoca.setEmail(temizEmail);
        yeniHoca.setSifreHash(passwordEncoder.encode(sifre));
        yeniHoca.setRol(HocaRol.HOCA); // İstemciden gelebilecek rol alanı kesinlikle yoksayılır
        yeniHoca.setAktif(true);
        yeniHoca.setOlusturmaZamani(simdi);
        yeniHoca.setGuncellemeZamani(simdi);
        yeniHoca.setSonGirisZamani(simdi);

        Hoca kaydedilen = hocaRepository.saveAndFlush(yeniHoca);

        List<Map<String, Object>> atananDersler = atomikDersleriBagla(kaydedilen.getHocaId(), dersIdListesi);
        String token = jwtServisi.tokenUret(kaydedilen);

        Map<String, Object> yanit = new LinkedHashMap<>();
        yanit.put("status", "success");
        yanit.put("message", "Öğretmen kaydı başarıyla oluşturuldu.");
        yanit.put("token", token);
        yanit.put("tokenTipi", "Bearer");
        yanit.put("gecerlilikSuresiDakika", jwtServisi.getGecerlilikDakika());
        yanit.put("hoca", hocaProfilMap(kaydedilen, atananDersler.size()));
        yanit.put("atananDersler", atananDersler);
        return yanit;
    }

    @Transactional
    public Map<String, Object> girisYap(String kullaniciAdi, String sifre) {
        if (kullaniciAdi == null || kullaniciAdi.trim().isEmpty()) {
            throw new GecersizIstekException("'kullaniciAdi' alanı zorunludur.");
        }
        if (sifre == null || sifre.isEmpty()) {
            throw new GecersizIstekException("'sifre' alanı zorunludur.");
        }

        Hoca hoca = hocaRepository.findByKullaniciAdiIgnoreCase(kullaniciAdi.trim())
                .orElseThrow(() -> new KimlikDogrulamaException("Kullanıcı adı veya şifre hatalı."));

        if (!hoca.isAktif()) {
            throw new KimlikDogrulamaException("Kullanıcı hesabınız pasif durumdadır. Yönetici ile iletişime geçin.");
        }

        if (!passwordEncoder.matches(sifre, hoca.getSifreHash())) {
            throw new KimlikDogrulamaException("Kullanıcı adı veya şifre hatalı.");
        }

        hoca.setSonGirisZamani(OffsetDateTime.now(ISTANBUL_ZONE));
        hocaRepository.save(hoca);

        long dersSayisi = dersRepository.countByHoca_HocaId(hoca.getHocaId());
        String token = jwtServisi.tokenUret(hoca);

        Map<String, Object> yanit = new LinkedHashMap<>();
        yanit.put("status", "success");
        yanit.put("message", "Giriş başarılı.");
        yanit.put("token", token);
        yanit.put("tokenTipi", "Bearer");
        yanit.put("gecerlilikSuresiDakika", jwtServisi.getGecerlilikDakika());
        yanit.put("hoca", hocaProfilMap(hoca, dersSayisi));
        return yanit;
    }

    public Map<String, Object> kendiProfiliniGetir() {
        AktifKullanici ak = yetkiServisi.aktifKullanici();
        Hoca hoca = hocaRepository.findById(ak.hocaId())
                .orElseThrow(() -> new KimlikDogrulamaException("Kullanıcı hesabı bulunamadı."));
        long dersSayisi = dersRepository.countByHoca_HocaId(hoca.getHocaId());
        return hocaProfilMap(hoca, dersSayisi);
    }

    @Transactional
    public Map<String, Object> profilGuncelle(String yeniAdSoyad, String yeniEmail, boolean emailGonderildi) {
        AktifKullanici ak = yetkiServisi.aktifKullanici();
        Hoca hoca = hocaRepository.findById(ak.hocaId())
                .orElseThrow(() -> new KimlikDogrulamaException("Kullanıcı hesabı bulunamadı."));

        if (yeniAdSoyad != null && !yeniAdSoyad.trim().isEmpty()) {
            hoca.setAdSoyad(adSoyadDogrula(yeniAdSoyad));
        }
        if (emailGonderildi) {
            hoca.setEmail(emailDogrula(yeniEmail));
        }
        hoca.setGuncellemeZamani(OffsetDateTime.now(ISTANBUL_ZONE));
        Hoca kaydedilen = hocaRepository.save(hoca);

        long dersSayisi = dersRepository.countByHoca_HocaId(kaydedilen.getHocaId());
        Map<String, Object> yanit = new LinkedHashMap<>();
        yanit.put("status", "success");
        yanit.put("message", "Profil bilgileri güncellendi.");
        yanit.put("data", hocaProfilMap(kaydedilen, dersSayisi));
        return yanit;
    }

    @Transactional
    public Map<String, Object> sifreDegistir(String mevcutSifre, String yeniSifre) {
        if (mevcutSifre == null || mevcutSifre.isEmpty()) {
            throw new GecersizIstekException("'mevcutSifre' alanı zorunludur.");
        }
        sifreDogrula(yeniSifre);

        AktifKullanici ak = yetkiServisi.aktifKullanici();
        Hoca hoca = hocaRepository.findById(ak.hocaId())
                .orElseThrow(() -> new KimlikDogrulamaException("Kullanıcı hesabı bulunamadı."));

        if (!passwordEncoder.matches(mevcutSifre, hoca.getSifreHash())) {
            throw new GecersizIstekException("Mevcut şifreniz hatalı.");
        }

        hoca.setSifreHash(passwordEncoder.encode(yeniSifre));
        hoca.setGuncellemeZamani(OffsetDateTime.now(ISTANBUL_ZONE));
        hocaRepository.save(hoca);

        Map<String, Object> yanit = new LinkedHashMap<>();
        yanit.put("status", "success");
        yanit.put("message", "Şifreniz başarıyla güncellendi.");
        return yanit;
    }

    // ==================== ADMIN İŞLEMLERİ ====================

    public List<Map<String, Object>> tumHocalariGetir() {
        yetkiServisi.adminZorunlu();
        List<Hoca> hocalar = hocaRepository.findAllByOrderByHocaIdAsc();
        Map<Integer, Long> dersSayilari = new HashMap<>();
        for (Object[] r : dersRepository.countGroupByHoca()) {
            dersSayilari.put((Integer) r[0], (Long) r[1]);
        }

        List<Map<String, Object>> liste = new ArrayList<>(hocalar.size());
        for (Hoca h : hocalar) {
            liste.add(hocaProfilMap(h, dersSayilari.getOrDefault(h.getHocaId(), 0L)));
        }
        return liste;
    }

    @Transactional
    public Map<String, Object> adminHocaOlustur(String adSoyad,
                                                String kullaniciAdi,
                                                String sifre,
                                                String email,
                                                String rolMetni,
                                                List<Integer> dersIdListesi) {
        yetkiServisi.adminZorunlu();

        String temizAdSoyad = adSoyadDogrula(adSoyad);
        String temizKullaniciAdi = kullaniciAdiDogrula(kullaniciAdi);
        sifreDogrula(sifre);
        String temizEmail = emailDogrula(email);

        HocaRol rol = HocaRol.HOCA;
        if (rolMetni != null && !rolMetni.trim().isEmpty()) {
            try {
                rol = HocaRol.valueOf(rolMetni.trim().toUpperCase(Locale.ROOT));
            } catch (IllegalArgumentException ex) {
                throw new GecersizIstekException("Geçersiz rol değeri: " + rolMetni + " ('HOCA' veya 'ADMIN' olmalıdır).");
            }
        }

        if (hocaRepository.existsByKullaniciAdiIgnoreCase(temizKullaniciAdi)) {
            throw new CakismaException("Bu kullanıcı adı zaten kullanılıyor: " + temizKullaniciAdi);
        }

        OffsetDateTime simdi = OffsetDateTime.now(ISTANBUL_ZONE);
        Hoca yeni = new Hoca();
        yeni.setAdSoyad(temizAdSoyad);
        yeni.setKullaniciAdi(temizKullaniciAdi);
        yeni.setEmail(temizEmail);
        yeni.setSifreHash(passwordEncoder.encode(sifre));
        yeni.setRol(rol);
        yeni.setAktif(true);
        yeni.setOlusturmaZamani(simdi);
        yeni.setGuncellemeZamani(simdi);

        Hoca kaydedilen = hocaRepository.saveAndFlush(yeni);
        List<Map<String, Object>> atananDersler = atomikDersleriBagla(kaydedilen.getHocaId(), dersIdListesi);

        Map<String, Object> yanit = new LinkedHashMap<>();
        yanit.put("status", "success");
        yanit.put("message", "Kullanıcı hesabı oluşturuldu.");
        yanit.put("data", hocaProfilMap(kaydedilen, atananDersler.size()));
        yanit.put("atananDersler", atananDersler);
        return yanit;
    }

    @Transactional
    public Map<String, Object> adminHocaAktiflikGuncelle(Integer hocaId, boolean aktif) {
        yetkiServisi.adminZorunlu();
        if (hocaId == null) {
            throw new GecersizIstekException("'hocaId' boş olamaz.");
        }
        AktifKullanici ak = yetkiServisi.aktifKullanici();
        if (!aktif && Objects.equals(ak.hocaId(), hocaId)) {
            throw new CakismaException("Kendi aktif yönetici hesabınızı pasif hale getiremezsiniz.");
        }

        Hoca hoca = hocaRepository.findById(hocaId)
                .orElseThrow(() -> new KayitBulunamadiException("Öğretmen hesabı bulunamadı (ID: " + hocaId + ")"));

        hoca.setAktif(aktif);
        hoca.setGuncellemeZamani(OffsetDateTime.now(ISTANBUL_ZONE));
        Hoca kaydedilen = hocaRepository.save(hoca);
        long dersSayisi = dersRepository.countByHoca_HocaId(hocaId);

        Map<String, Object> yanit = new LinkedHashMap<>();
        yanit.put("status", "success");
        yanit.put("message", aktif ? "Hesap aktif hale getirildi." : "Hesap pasif hale getirildi.");
        yanit.put("data", hocaProfilMap(kaydedilen, dersSayisi));
        return yanit;
    }

    @Transactional
    public Map<String, Object> adminDersHocasiDegistir(Integer dersId, Integer yeniHocaId) {
        yetkiServisi.adminZorunlu();
        if (dersId == null) {
            throw new GecersizIstekException("'dersId' boş olamaz.");
        }
        Ders ders = dersRepository.findByIdWithHoca(dersId)
                .orElseThrow(() -> new KayitBulunamadiException("Ders bulunamadı (ID: " + dersId + ")"));

        Hoca yeniHoca = null;
        if (yeniHocaId != null) {
            yeniHoca = hocaRepository.findById(yeniHocaId)
                    .orElseThrow(() -> new KayitBulunamadiException("Atanacak öğretmen bulunamadı (ID: " + yeniHocaId + ")"));
        }

        ders.setHoca(yeniHoca);
        Ders kaydedilen = dersRepository.save(ders);

        Map<String, Object> dersMap = new LinkedHashMap<>();
        dersMap.put("dersId", kaydedilen.getDersId());
        dersMap.put("dersKodu", kaydedilen.getDersKodu());
        dersMap.put("dersAdi", kaydedilen.getDersAdi());
        dersMap.put("hocaId", yeniHoca != null ? yeniHoca.getHocaId() : null);
        dersMap.put("hocaAdSoyad", yeniHoca != null ? yeniHoca.getAdSoyad() : null);
        dersMap.put("hocaKullaniciAdi", yeniHoca != null ? yeniHoca.getKullaniciAdi() : null);
        dersMap.put("sahipsizMi", yeniHoca == null);

        Map<String, Object> yanit = new LinkedHashMap<>();
        yanit.put("status", "success");
        yanit.put("message", yeniHoca != null
                ? "Ders '" + yeniHoca.getAdSoyad() + "' öğretmenine atandı."
                : "Ders boşa çıkarıldı (sahipsiz).");
        yanit.put("data", dersMap);
        return yanit;
    }

    // ==================== YARDIMCI METOTLAR ====================

    private List<Map<String, Object>> atomikDersleriBagla(Integer hocaId, List<Integer> dersIdListesi) {
        if (dersIdListesi == null || dersIdListesi.isEmpty()) {
            return List.of();
        }
        Set<Integer> tekilDersIdler = new LinkedHashSet<>(dersIdListesi);
        for (Integer dersId : tekilDersIdler) {
            if (!dersRepository.existsById(dersId)) {
                throw new KayitBulunamadiException("Seçilen ders bulunamadı (ID: " + dersId + ")");
            }
            int etkilenen = dersRepository.dersiSahiplenAtomik(dersId, hocaId);
            if (etkilenen == 0) {
                throw new CakismaException("Seçilen ders (ID: " + dersId + ") zaten başka bir öğretmene atanmış.");
            }
        }

        List<Ders> baglananlar = dersRepository.findByHocaIdWithHocaOrderByDersIdAsc(hocaId);
        List<Map<String, Object>> sonuc = new ArrayList<>(baglananlar.size());
        for (Ders d : baglananlar) {
            Map<String, Object> m = new LinkedHashMap<>();
            m.put("dersId", d.getDersId());
            m.put("dersKodu", d.getDersKodu());
            m.put("dersAdi", d.getDersAdi());
            sonuc.add(m);
        }
        return sonuc;
    }

    public Map<String, Object> hocaProfilMap(Hoca h, long dersSayisi) {
        Map<String, Object> map = new LinkedHashMap<>();
        map.put("hocaId", h.getHocaId());
        map.put("adSoyad", h.getAdSoyad());
        map.put("kullaniciAdi", h.getKullaniciAdi());
        map.put("email", h.getEmail());
        map.put("rol", h.getRol().name());
        map.put("aktif", h.isAktif());
        map.put("dersSayisi", dersSayisi);
        map.put("olusturmaZamani", formatZaman(h.getOlusturmaZamani()));
        map.put("guncellemeZamani", formatZaman(h.getGuncellemeZamani()));
        map.put("sonGirisZamani", formatZaman(h.getSonGirisZamani()));
        return map;
    }

    private String adSoyadDogrula(String adSoyad) {
        if (adSoyad == null || adSoyad.trim().isEmpty()) {
            throw new GecersizIstekException("'adSoyad' alanı zorunludur.");
        }
        String temiz = adSoyad.trim();
        if (temiz.length() > 100) {
            throw new GecersizIstekException("'adSoyad' en fazla 100 karakter olabilir.");
        }
        return temiz;
    }

    private String kullaniciAdiDogrula(String kullaniciAdi) {
        if (kullaniciAdi == null || kullaniciAdi.trim().isEmpty()) {
            throw new GecersizIstekException("'kullaniciAdi' alanı zorunludur.");
        }
        String temiz = kullaniciAdi.trim();
        if (temiz.length() < 3 || temiz.length() > 50) {
            throw new GecersizIstekException("'kullaniciAdi' 3 ile 50 karakter arasında olmalıdır.");
        }
        if (temiz.chars().anyMatch(Character::isWhitespace)) {
            throw new GecersizIstekException("'kullaniciAdi' boşluk karakteri içeremez.");
        }
        return temiz;
    }

    private void sifreDogrula(String sifre) {
        if (sifre == null || sifre.isBlank()) {
            throw new GecersizIstekException("'sifre' boş veya yalnızca boşluklardan oluşamaz.");
        }
        if (sifre.length() < 6 || sifre.length() > 128) {
            throw new GecersizIstekException("'sifre' en az 6, en fazla 128 karakter olmalıdır.");
        }
    }

    private String emailDogrula(String email) {
        if (email == null || email.trim().isEmpty()) {
            return null;
        }
        String temiz = email.trim();
        if (temiz.length() > 150 || !temiz.contains("@")) {
            throw new GecersizIstekException("Geçersiz e-posta adresi formatı: " + temiz);
        }
        return temiz;
    }

    private String formatZaman(OffsetDateTime odt) {
        if (odt == null) {
            return null;
        }
        return odt.atZoneSameInstant(ISTANBUL_ZONE).toOffsetDateTime().toString();
    }
}
