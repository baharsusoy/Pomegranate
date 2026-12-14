# Pomegranate Backend — Öğretmen Kimlik Doğrulama (JWT), Profil ve Ders Sahipliği Entegrasyon Raporu

Bu doküman, `db_bahar` branch'inde devreye alınan **Stateless JWT Kimlik Doğrulama (Authentication)**, **Öğretmen Kayıt & Ders Seçimi**, **Profil Yönetimi** ve **Ders Sahipliği (Authorization)** güncellemelerinin frontend/mobil tarafında entegrasyonu için hazırlanmıştır.

---

## 1. Backend'de Yapılan Değişikliklerin Özeti

1. **JWT Tabanlı Kimlik Doğrulama:**
   - Giriş, kayıt ve boşta ders listesi dışındaki **tüm `/api/**` uç noktaları artık JWT korumalıdır.**
   - Korumalı her istekte `Authorization: Bearer <token>` HTTP başlığı zorunludur.
   - Token geçerlilik süresi varsayılan **12 saat (`720` dakika)** olarak ayarlanmıştır (refresh token mekanizması yoktur; süre dolduğunda `401` döner ve kullanıcı tekrar giriş yapar).
2. **Kullanıcı Adı Odaklı Kayıt ve Atomik Ders Seçimi:**
   - Mevcut dersler başlangıçta sahipsiz (`hoca_id = NULL`) bırakılmıştır.
   - Kayıt ekranı açıldığında frontend `GET /api/auth/available-courses` (tokensız) çağrısıyla boşta olan dersleri çekip çoklu seçim (checkbox/multi-select) olarak gösterebilir.
   - Öğretmen kayıt olurken (`POST /api/auth/register`) seçtiği derslerin ID listesini (`dersIdListesi`) gönderir. Seçilen derslerden herhangi biri o sırada başka bir hoca tarafından alınmışsa backend **409 Conflict** döner ve yarım kullanıcı oluşturmaz (tam rollback).
   - Kayıt başarılı olduğunda doğrudan **JWT token** döner; ayrıca login isteği atmaya gerek kalmadan ana ekrana geçilebilir.
3. **Ders Sahipliği İzolasyonu:**
   - `GET /api/courses` artık giriş yapan öğretmenin **yalnızca kendi derslerini** döndürür (`ADMIN` tüm dersleri görür).
   - `POST /api/courses` ile eklenen yeni ders otomatik olarak token sahibi öğretmene bağlanır.
   - Başka bir öğretmene ait (veya henüz sahipsiz) bir ders, oturum, yoklama, istatistik veya CSV raporuna erişilmeye çalışıldığında **403 Forbidden** döner.
   - Kayıttan sonra boşta kalan bir dersi sonradan üzerine almak isteyen öğretmen `POST /api/courses/{dersId}/claim` ucunu kullanabilir.
4. **Ortak Öğrenci Havuzu Politikası:**
   - Giriş yapmış tüm öğretmenler öğrenci listeleyebilir (`GET /api/students`, `/api/students/light`), yeni öğrenci/yüz kaydedebilir (`POST /api/students/enroll`) ve güncelleyebilir (`PUT /api/students/{ogrenciNo}`).
   - Öğrenci silme (`DELETE /api/students/{id}` ve `/api/students/by-no/{no}`) tüm dersleri etkilediği için **yalnızca `ADMIN` rolüne açıktır** (`HOCA` çağırırsa `403` döner).
   - `GET /api/attendance/student/{ogrenciNo}` ve `GET /api/students/{ogrenciNo}/courses` uçları `HOCA` rolünde yalnızca o hocanın kendi derslerindeki kayıtları döndürür.

---

## 2. Standart Header ve Hata Formatları (401 / 403 / 404 / 409)

### İstek Başlıkları (Korumalı Uç Noktalar İçin)
```http
Authorization: Bearer <jwt_token>
Content-Type: application/json; charset=utf-8
Accept: application/json
```
*(CORS yapılandırması `Authorization` istek başlığına, `OPTIONS` preflight isteklerine ve CSV indirmeleri için `Content-Disposition` yanıt başlığına izin verecek şekilde açılmıştır.)*

### Standart Hata Yanıtı Gövdesi
Spring Security filtre hataları (`401` / `403`) dahil **tüm hatalar** aynı JSON şemasıyla döner:
```json
{
  "status": "error",
  "message": "Kullanıcıya gösterilebilecek Türkçe hata açıklaması."
}
```

### HTTP Durum Kodlarına Göre Frontend Davranışı
| HTTP Kodu | Ne Zaman Döner? | Önerilen Frontend Aksiyonu |
| :---: | :--- | :--- |
| **401 Unauthorized** | Token gönderilmedi, süresi doldu, imzası geçersiz, hesap pasife alındı veya login'de kullanıcı adı/şifre hatalı. | Login ekranı dışındaysa saklanan token'ı temizle ve kullanıcıyı **Giriş (Login)** ekranına yönlendir. |
| **403 Forbidden** | Token geçerli ancak ders/oturum/yoklama başka bir hocaya ait, ders sahipsiz veya işlem `ADMIN` yetkisi gerektiriyor (örn. öğrenci silme). | Kullanıcıyı sistemden **atma** (token geçerli); ekranda `message` bilgisini uyarı/toast olarak göster. |
| **404 Not Found** | İstenen ders, oturum, öğrenci veya yoklama kaydı veritabanında yok. | Bulunamadı uyarısı göster ve listeyi yenile. |
| **409 Conflict** | Kullanıcı adı alınmış, seçilen ders başka hoca tarafından sahiplenilmiş, derste zaten açık oturum var vb. | `message` alanını form/uyarı olarak göster (ör. kayıt ekranındaysa `available-courses` listesini tazele). |
| **400 Bad Request** | Zorunlu alan eksik, şifre 6 karakterden kısa, mevcut şifre yanlış veya format hatalı. | Form doğrulama hatası olarak göster. |

---

## 3. Kayıt Ekranı Önerilen Akışı (`available-courses` -> `register`)

1. Kullanıcı **Kayıt Ol** ekranını açtığında `GET /api/auth/available-courses` çağrılır (token gerekmez).
2. Dönen listedeki dersler (`dersId`, `dersKodu`, `dersAdi`) çoklu seçilebilir liste olarak gösterilir (ders seçmek opsiyoneldir; hoca ders seçmeden de kayıt olup sonradan ders ekleyebilir veya `/claim` ile alabilir).
3. Form gönderildiğinde `POST /api/auth/register` çağrılır.
4. `200 OK` dönerse yanıttaki `token` güvenli depolamaya (SecureStorage / SharedPreferences) kaydedilir ve doğrudan uygulama ana ekranına geçilir.
5. `409 Conflict` dönerse `message` gösterilir ve ders listesini güncellemek için `GET /api/auth/available-courses` tekrar çağrılır.

---

## 4. Yeni Eklenen Endpoint'ler ve JSON Örnekleri

### 4.1. Boşta (Sahipsiz) Dersleri Listele — `GET /api/auth/available-courses`
- **Auth:** Gerekmez (`permitAll`)
- **Response (`200 OK`):**
```json
[
  {
    "dersId": 1,
    "dersKodu": "BSM301",
    "dersAdi": "İşletim Sistemleri"
  },
  {
    "dersId": 2,
    "dersKodu": "BSM317",
    "dersAdi": "Yazılım Mühendisliği"
  }
]
```

### 4.2. Öğretmen Kayıt Ol — `POST /api/auth/register`
- **Auth:** Gerekmez (`permitAll`)
- **Kurallar:** `kullaniciAdi` 3-50 karakter ve boşluksuz, `sifre` en az 6 karakter olmalıdır. `email` ve `dersIdListesi` opsiyoneldir. Rol her zaman `HOCA` olarak açılır.
- **Request Body:**
```json
{
  "adSoyad": "Dr. Ayşe Yılmaz",
  "kullaniciAdi": "ayse_yilmaz",
  "sifre": "GucluSifre123",
  "email": "ayse@universite.edu.tr",
  "dersIdListesi": [1, 2]
}
```
- **Response (`200 OK`):**
```json
{
  "status": "success",
  "message": "Öğretmen kaydı başarıyla oluşturuldu.",
  "token": "eyJhbGciOiJIUzI1NiJ9...",
  "tokenTipi": "Bearer",
  "gecerlilikSuresiDakika": 720,
  "hoca": {
    "hocaId": 2,
    "adSoyad": "Dr. Ayşe Yılmaz",
    "kullaniciAdi": "ayse_yilmaz",
    "email": "ayse@universite.edu.tr",
    "rol": "HOCA",
    "aktif": true,
    "dersSayisi": 2,
    "olusturmaZamani": "2026-12-14T09:00:00+03:00",
    "guncellemeZamani": "2026-12-14T09:00:00+03:00",
    "sonGirisZamani": "2026-12-14T09:00:00+03:00"
  },
  "atananDersler": [
    {
      "dersId": 1,
      "dersKodu": "BSM301",
      "dersAdi": "İşletim Sistemleri"
    },
    {
      "dersId": 2,
      "dersKodu": "BSM317",
      "dersAdi": "Yazılım Mühendisliği"
    }
  ]
}
```

### 4.3. Giriş Yap — `POST /api/auth/login`
- **Auth:** Gerekmez (`permitAll`). `kullaniciAdi` büyük/küçük harf duyarsızdır.
- **Request Body:**
```json
{
  "kullaniciAdi": "ayse_yilmaz",
  "sifre": "GucluSifre123"
}
```
- **Response (`200 OK`):**
```json
{
  "status": "success",
  "message": "Giriş başarılı.",
  "token": "eyJhbGciOiJIUzI1NiJ9...",
  "tokenTipi": "Bearer",
  "gecerlilikSuresiDakika": 720,
  "hoca": {
    "hocaId": 2,
    "adSoyad": "Dr. Ayşe Yılmaz",
    "kullaniciAdi": "ayse_yilmaz",
    "email": "ayse@universite.edu.tr",
    "rol": "HOCA",
    "aktif": true,
    "dersSayisi": 2,
    "olusturmaZamani": "2026-12-14T09:00:00+03:00",
    "guncellemeZamani": "2026-12-14T09:00:00+03:00",
    "sonGirisZamani": "2026-12-14T10:30:00+03:00"
  }
}
```

### 4.4. Kendi Profilimi Getir — `GET /api/auth/me` *(Alias: `GET /api/profile`)*
- **Auth:** `Authorization: Bearer <token>`
- **Response (`200 OK`):** Yukarıdaki `hoca` JSON nesnesini doğrudan döndürür (`dersSayisi` dahil, şifre bilgisi kesinlikle bulunmaz).

### 4.5. Profil Güncelle — `PUT /api/profile`
- **Auth:** `Authorization: Bearer <token>`
- **Request Body:**
```json
{
  "adSoyad": "Prof. Dr. Ayşe Yılmaz",
  "email": "ayse.yilmaz@universite.edu.tr"
}
```
*(E-postayı temizlemek için `"email": ""` veya `"email": null` gönderilebilir.)*
- **Response (`200 OK`):** `{"status": "success", "message": "Profil bilgileri güncellendi.", "data": { ...hoca... }}`

### 4.6. Şifre Değiştir — `PUT /api/profile/password`
- **Auth:** `Authorization: Bearer <token>`
- **Request Body:**
```json
{
  "mevcutSifre": "GucluSifre123",
  "yeniSifre": "YeniGucluSifre456"
}
```
*(Mevcut şifre yanlış girilirse kullanıcıyı oturumdan düşürmemek için `401` yerine `400 Bad Request` döner.)*
- **Response (`200 OK`):** `{"status": "success", "message": "Şifreniz başarıyla güncellendi."}`

### 4.7. Boşta Kalan Bir Dersi Sonradan Sahiplen — `POST /api/courses/{dersId}/claim`
- **Auth:** `Authorization: Bearer <token>`
- **Request Body:** Yok
- **Response (`200 OK`):**
```json
{
  "status": "success",
  "message": "Ders başarıyla üzerinize alındı: BSM308",
  "data": {
    "dersId": 3,
    "dersKodu": "BSM308",
    "dersAdi": "Web Programlama",
    "hocaId": 2,
    "hocaAdSoyad": "Dr. Ayşe Yılmaz",
    "hocaKullaniciAdi": "ayse_yilmaz",
    "sahipsizMi": false
  }
}
```
*(Ders zaten alınmışsa `409 Conflict`, ders yoksa `404 Not Found` döner.)*

### 4.8. Admin Yönetim Uç Noktaları *(Yalnızca `rol == "ADMIN"`)*
| Metot | Endpoint | Request Body | Açıklama |
| :--- | :--- | :--- | :--- |
| `GET` | `/api/admin/hocalar` | - | Sistemdeki tüm öğretmen/admin hesaplarını ve ders sayılarını listeler. |
| `POST` | `/api/admin/hocalar` | `{"adSoyad","kullaniciAdi","sifre","email"?,"rol"?:"HOCA"\|"ADMIN","dersIdListesi"?:[...]}` | Admin eliyle yeni hoca veya admin hesabı açar. |
| `PATCH` *(veya `PUT`/`POST`)* | `/api/admin/hocalar/{hocaId}/status` | `{"aktif": false}` | Hesabı pasif/aktif yapar. Pasife alınan hocanın mevcut token'ı anında `401` döndürmeye başlar. |
| `PATCH` *(veya `PUT`/`POST`)* | `/api/admin/courses/{dersId}/hoca` | `{"hocaId": 2}` veya boşa çıkarmak için `{"hocaId": null}` | Dersin öğretmenini değiştirir veya dersi tekrar sahipsiz (`available-courses`) yapar. |

---

## 5. Mevcut Uç Noktalarda Değişen Davranışlar (Özet Tablo)

> **Önemli:** Aşağıdaki mevcut uç noktaların **tamamında** artık `Authorization: Bearer <token>` başlığı zorunludur. İstek/yanıt şemaları geriye uyumlu korunmuştur.

| Metot & Endpoint | Yeni Yetki / Davranış |
| :--- | :--- |
| `GET /api/courses` | **`HOCA`:** Yalnızca kendi derslerini görür. **`ADMIN`:** Sahipli ve sahipsiz tüm dersleri görür. Her ders nesnesine ek olarak `hocaId`, `hocaAdSoyad`, `hocaKullaniciAdi`, `sahipsizMi` alanları eklendi (`dersId`, `dersKodu`, `dersAdi` aynen korundu). |
| `POST /api/courses` | Oluşturulan ders otomatik olarak token sahibi öğretmene bağlanır (`ADMIN` isteğe bağlı `hocaId` veya `"sahipsiz": true` gönderebilir). |
| `DELETE /api/courses/{dersId}` | Yalnızca dersin sahibi öğretmen veya `ADMIN` silebilir; aksi halde **403**. |
| `GET /api/courses/{dersId}/stats` & `report.csv` | Yalnızca dersin sahibi veya `ADMIN` erişebilir; aksi halde **403**. CSV indirmede `Authorization` başlığı gönderilmelidir. |
| `/api/courses/{dersId}/students/**` *(GET, POST, `/bulk`, `/available`, `/faces`, DELETE)* | Yalnızca dersin sahibi veya `ADMIN` işlem yapabilir; aksi halde **403**. |
| `/api/courses/{dersId}/sessions` & `/sessions/{oturumId}/**` *(açma, kapama, reopen, silme, scan, bulk_scan, attendance, status)* | Yalnızca oturumun bağlı olduğu dersin sahibi veya `ADMIN` işlem yapabilir; aksi halde **403**. |
| `POST /api/attendance/scan` & `/bulk_scan` & `GET /api/attendance/{dersId}/**` & `DELETE /api/attendance/{yoklamaId}` | Yalnızca ilgili dersin sahibi veya `ADMIN` erişebilir; aksi halde **403**. |
| `GET /api/attendance/student/{ogrenciNo}` & `GET /api/students/{ogrenciNo}/courses` | `HOCA` rolünde yalnızca o hocanın kendi derslerine ait kayıtlar filtrelenerek döner (`ADMIN` tümünü görür). |
| `GET /api/students`, `/students/light`, `/{no}`, `POST /students/enroll`, `PUT /students/{no}` | Giriş yapmış tüm öğretmenlere (`HOCA` ve `ADMIN`) açıktır. |
| `DELETE /api/students/{ogrenciId}` & `/students/by-no/{ogrenciNo}` | **Yalnızca `ADMIN`** silebilir; `HOCA` için **403 Forbidden** döner. |

---

## 6. Test Ortamı Giriş Bilgileri Notu

- Veritabanında başlangıçta tüm dersler (`BSM301`, `BSM317`, `BSM308`, `BSM311`, `BSM335`, `BSM303`) sahipsiz (`available-courses` listesinde) durumdadır.
- Öğretmen akışını test etmek için doğrudan **Kayıt Ol (`POST /api/auth/register`)** ekranından yeni öğretmen hesabı açıp istediğiniz dersleri seçebilirsiniz.
- Sistem yöneticisi hesabı kullanıcı adı: **`admin`** *(Şifre bilgisi güvenlik gereği repoya yazılmamıştır; ekip içi özel kanaldan paylaşılacaktır).*
