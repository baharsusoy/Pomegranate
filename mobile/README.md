# Pomegranate · Mobil (Flutter)

Öğretmenin telefonunda çalışan kiosk tarzı yoklama uygulaması. Arayüz, tasarım tuvalindeki
**Nar · Hibrit** temasıyla yazıldı (varsayılan). Ayarlar → Görünüm'den **Nar · Koyu**'ya
ya da sistem temasına geçilebilir.

## Kurulum (Windows)

1. Flutter **3.47** veya üstü kurulu olmalı (`flutter --version`). Daha eskiyse önce
   `flutter upgrade` çalıştır. Paketler en güncel sürümlerinde (camera 0.12, ML Kit 0.15,
   tflite_flutter 0.12) ve bu sürümler Flutter 3.47 istiyor.
2. **Yüz modeli:** `mobile/assets/models/mobilefacenet.tflite` repoda hazır (5,2 MB).
   Kaynağı: github.com/MCarlomagno/FaceRecognitionAuth → `assets/mobilefacenet.tflite`.
   Bu repoda lisans dosyası yok; ödev ve demo için sorun olmaz, ama yayına çıkmadan önce
   lisansı açık bir MobileFaceNet modeline geçin.
   - Girdi 112×112×3, çıktı 192 boyutlu vektör. Uygulama boyutları dosyadan kendisi okur.
   - Model yoksa uygulama yine açılır. Kiosk o durumda "Listeden seç" ile, yani B planıyla
     çalışır.
3. `mobile` klasöründe telefonu bağlayıp:
   ```powershell
   flutter pub get
   flutter run
   ```
   `android/` klasörü repoda hazır geliyor ve içinde şu ayarlar zaten yapılmış durumda:
   kamera izni, yerel ağdaki `http://` backend için `usesCleartextTraffic`, `minSdk 26`, ve
   `tflite_flutter` için Kotlin/Java hedef uyarısı (`kotlin.jvm.target.validation.mode=warning`).
   Bu kurulum Flutter 3.47.7 ile `flutter build apk` üzerinden debug ve release olarak test edildi.
   `android_kurulum.ps1` betiği yalnızca `android/` klasörünü sıfırdan oluşturman gerekirse lazım.
4. Uygulamada **Ayarlar → Backend adresi** alanına laptopun IP'sini yaz
   (ör. `http://192.168.1.24:8080`), sonra **Bağlantıyı test et**'e bas. Telefon ile laptop
   aynı Wi-Fi ağında olmalı.

## Yapı

```
lib/
  main.dart                 Tema (Hibrit varsayılan) + 3 sekmeli kabuk
  theme/app_theme.dart      NarColors: hibrit & koyu paletleri, yazı tipleri
  settings.dart             Backend adresi, eşik, tema (shared_preferences)
  api/api_client.dart       14 endpoint'in hepsi (/api/...) + sync taslağı
  db/yerel_db.dart          Telefondaki SQLite: dersler, öğrenciler, yoklamalar, meta
  sync/sync_uzak.dart       Sync'in sunucu tarafı (şimdiki endpoint'ler / toplu sync)
  kuyruk.dart               Tek tuş sync + çevrimdışı yoklama kuyruğu
  models/models.dart        Ders, Ogrenci, YoklamaKaydi, YuzVektoru
  face/face_service.dart    ML Kit yüz tespiti → kırpma → MobileFaceNet → kosinüs eşleştirme
  widgets/nar_widgets.dart  Bordo başlık bloğu, alt menü, rozet, avatar…
  screens/                  7 ekran + öğrenci seçici
```

## Ekran ↔ veri

Bütün ekranlar **yalnızca telefondaki SQLite'tan okur**; sunucu kapalıyken de uygulama açılır.
Sunucu sadece sync'te ve sunucunun numara vermesi gereken işlemlerde kullanılır.

| Ekran | Okuma (telefondan) | Sunucu gerektiren işlem |
|---|---|---|
| Dersler | dersler, bugünkü katılım | ders ekleme (`POST /courses`) |
| Ders detayı | bugün / tarih / tüm geçmiş, gelmeyenler | sunucudaki kaydı silme, ders silme |
| Kayıtlı öğrenciler (ders detayı → 👥) | derse kayıtlı öğrenciler | ekleme / çıkarma (`/courses/{id}/students`) |
| Kiosk | derse kayıtlı öğrenciler + yüz vektörleri, bugünkü sayı | yok: yoklama telefona yazılır, arka planda gönderilir |
| Öğrenciler | öğrenci listesi | yok |
| Öğrenci kaydı | aynı yüz kontrolü | kayıt / yeniden tanıtma |
| Öğrenci detayı | öğrenci, yoklama geçmişi | ad düzenleme, silme |
| Devam raporu | dersin geçmişi + öğrenciler | yok |

Sync (`Ayarlar → Senkronize et`, açılışta arka planda bir kez, listeyi aşağı çekince):
`GET /courses` + `GET /students` → bekleyen yoklamalar ders başına tek `POST /attendance/bulk_scan`
(ardından `GET /attendance/{id}` ile doğrulama) → her ders için `GET /attendance/course/{id}/all`
ve `GET /courses/{id}/students`. Sunucuda `bulk_scan` yoksa tek tek `POST /attendance/scan`'e dönülür.

**Derse kayıt:** Derse öğrenci atanınca kiosk yalnızca o öğrencilerle eşleştirir (kayıtsız biri
tanınmaz, yanlış eşleşme azalır) ve ders detayında "Gelmeyenler" listesi çıkar. Derse kimse
atanmamışsa kiosk tüm öğrencilerle eşleştirmeye devam eder.

## Yüz verisi formatı

`yuzFotoBase64` alanına fotoğraf **gönderilmez**. Bunun yerine yüz düz bakarken
otomatik alınan kareden çıkarılmış, L2-normalize edilmiş embedding JSON olarak gider:

```json
{"v":1,"embeddings":[[0.012,-0.034,...]]}
```

Kiosk her açılışta tüm öğrencileri çeker. Okunan yüzü her öğrencinin kayıtlı vektör(ler)iyle
karşılaştırır ve en yüksek kosinüs benzerliği eşiği (varsayılan 0.70) geçerse yoklamayı
gönderir.

## Özellikler (backend'e dokunmadan, tamamı uygulamada)

- **Çoklu kare kayıt:** Kayıtta yüz düz bakarken art arda 3 kare alınır (gözler açık olmalı);
  üçünün vektörü de saklanır, tek kötü kareye bağlı kalınmaz.
- **Aynı yüz kontrolü:** Kaydetmeden önce yüz tüm kayıtlı öğrencilerle karşılaştırılır; eşiği
  geçen bir benzerlik varsa "bu yüz X olarak kayıtlı olabilir" uyarısı çıkar.
- **Güvenli silme:** Ders/öğrenci silinmeden önce yoklama kayıtları mevcut
  `DELETE /attendance/{id}` ile temizlenir; backend'in foreign key hatası artık görünmez.
- **Devam raporu:** Ders detayı → 📈. Yapılan ders sayısı (yoklama olan farklı günler),
  öğrenci bazında devam yüzdesi, gün gün katılım; **Excel/CSV** olarak paylaşılabilir
  (`;` ayırıcı + UTF-8 BOM, Türkçe Excel'de doğru açılır). "Tüm öğrenciler" görünümü hiç
  gelmeyenleri %0 olarak gösterir.
- **Canlılık kontrolü (Ayarlar'dan açılır):** Tanınan öğrenciden gözlerini kısaca kapatıp
  açması istenir; ekrandaki bir fotoğraf bu adımı geçemez.
- **Önce telefon (SQLite) + tek tuş sync:** Dersler, öğrenciler (yüz vektörleriyle), yoklama
  geçmişi ve telefonda alınan yoklamalar telefondaki SQLite veritabanında (`pomegranate.db`,
  `sqflite`) durur ve bütün ekranlar oradan okur. İlk kurulumda sunucu açıkken **bir kez**
  senkronize etmek gerekir; sonra uygulama sunucusuz açılır. Kiosk yoklamayı anında telefona
  yazar, gönderilmemiş kayıtlar listelerde "Bekliyor" rozetiyle görünür. Uygulama açıkken
  bekleyenler 20 sn'de bir de denenir.
  Her yoklamanın telefonda üretilmiş bir UUID'si var; sunucu aynı kaydı iki kez alırsa çift
  kayıt açmamalı.

## Sync: backend'e toplu endpoint gelince

Sync'in sunucu tarafı `lib/sync/sync_uzak.dart` içindeki `SyncUzak` arayüzünün arkasında:

- **Şimdi (`MevcutEndpointSyncUzak`):** `GET /courses` + `GET /students` ile çeker,
  `POST /attendance/bulk_scan` ile ders başına toplu gönderir. `bulk_scan` hangi kaydı
  atladığını söylemediği için gönderimden sonra bugünkü liste çekilip doğrulanır. Backend
  yoklamayı isteğin geldiği güne yazdığı için **sadece bugünün** kayıtları gönderilir;
  önceki günlerinkiler telefonda bekler.
- **Endpoint'ler gelince (`TopluSyncUzak`):** `GET /api/sync/pull` ve `POST /api/sync/push`.

Değişecek iki yer:

1. `lib/api/api_client.dart` → `syncCek()` ve `syncGonder()`: URL ve JSON alan adlarını
   gerçek endpoint'e göre düzelt (şu anki biçim bir varsayım, yorumlarda yazıyor).
2. `lib/sync/sync_uzak.dart` → `const bool yeniSyncEndpointleriVar = true;`

Ekranlara, kuyruğa ve veritabanına dokunmak gerekmez. Bekleyen eski günlerin kayıtları da
o zaman kendi tarihleriyle gider.

## Bilinen sınırlar

- Kiosk kare kare `takePicture` ile çalışıyor: saniyede yaklaşık 1–2 okuma yapar. Bu
  sağlam ama yavaş bir yöntem. Gerekirse sonra kamera akışına (image stream) geçilebilir.
- Ders/öğrenci silme, önce yoklamaları tek tek sildiği için çok kayıtlı derslerde birkaç
  saniye sürebilir.
- Toplu sync endpoint'i gelene kadar önceki günlerden kalan yoklamalar gönderilemez
  (backend tarih almıyor); telefonda bekler, kaybolmaz.
- KVKK rıza kutusu yalnızca uygulamada var. Backend rızayı saklamıyor.
- Yazı tipleri (`google_fonts`) ilk açılışta internetten indirilir. İnternetsiz ortamda
  sistem fontu kullanılır.
