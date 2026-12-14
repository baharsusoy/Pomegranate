-- ============================================================================
-- Pomegranate V3 Migration: Öğretmen Profilleri (hocalar), JWT Kimlik Doğrulama
--                           ve Ders Sahipliği (dersler.hoca_id)
--
-- GÜVENLİK VE VERİ BÜTÜNLÜĞÜ GARANTİLERİ:
-- 1. Tüm işlemler tek bir transaction (BEGIN ... COMMIT) içinde çalışır.
-- 2. `ogrenciler` (ve `ogrenci_yuz_veri`), `ders_ogrenci`, `yoklama_oturumlari`
--    ve `yoklama` verilerine hiçbir şekilde dokunulmaz.
-- 3. `dersler.hoca_id` sütunu NULL (boş bırakılabilir) olarak eklenir; mevcut
--    dersler herhangi bir varsayılan hocaya atanmaz, kayıt ekranında seçilebilir
--    (sahipsiz) olarak kalır.
-- 4. Tekrar çalıştırılabilir (idempotent) yapıda tasarlanmıştır.
-- ============================================================================

BEGIN;

SET LOCAL client_encoding = 'UTF8';
SET LOCAL TIME ZONE 'Europe/Istanbul';

-- 1. hocalar tablosunu oluştur
CREATE TABLE IF NOT EXISTS public.hocalar (
    hoca_id           SERIAL PRIMARY KEY,
    ad_soyad          VARCHAR(100) NOT NULL,
    kullanici_adi     VARCHAR(50)  NOT NULL,
    email             VARCHAR(150),
    sifre_hash        VARCHAR(255) NOT NULL,
    rol               VARCHAR(20)  NOT NULL DEFAULT 'HOCA',
    aktif             BOOLEAN      NOT NULL DEFAULT TRUE,
    olusturma_zamani  TIMESTAMPTZ  NOT NULL DEFAULT CURRENT_TIMESTAMP,
    guncelleme_zamani TIMESTAMPTZ  NOT NULL DEFAULT CURRENT_TIMESTAMP,
    son_giris_zamani  TIMESTAMPTZ,
    CONSTRAINT chk_hoca_rol CHECK (rol IN ('HOCA', 'ADMIN'))
);

-- Büyük/küçük harf duyarsız kullanıcı adı tekilliği
CREATE UNIQUE INDEX IF NOT EXISTS uk_hocalar_kullanici_adi
    ON public.hocalar (lower(kullanici_adi));

-- 2. Başlangıç (seed) ADMIN hesabı (yalnızca BCrypt hash; düz metin şifre içermez)
INSERT INTO public.hocalar (ad_soyad, kullanici_adi, email, sifre_hash, rol, aktif)
SELECT
    'Sistem Yöneticisi',
    'admin',
    NULL,
    '$2a$10$PGYicLtCgVii5q5YPCDRdeP2MqbJlN9zz5s.t.EDAc1k.h3Z5s0zO',
    'ADMIN',
    TRUE
WHERE NOT EXISTS (
    SELECT 1 FROM public.hocalar WHERE lower(kullanici_adi) = 'admin'
)
ON CONFLICT DO NOTHING;

-- 3. dersler tablosuna NULL bırakılabilir hoca_id sütunu, RESTRICT FK ve indeks ekle
--    (KESİNLİKLE SET NOT NULL yapılmaz; mevcut dersler sahipsiz/seçilebilir kalır)
ALTER TABLE public.dersler
    ADD COLUMN IF NOT EXISTS hoca_id INTEGER;

ALTER TABLE public.dersler
    ALTER COLUMN hoca_id DROP NOT NULL;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.dersler'::regclass
          AND conname = 'fk_ders_hoca'
    ) THEN
        ALTER TABLE public.dersler
            ADD CONSTRAINT fk_ders_hoca
            FOREIGN KEY (hoca_id) REFERENCES public.hocalar(hoca_id) ON DELETE RESTRICT;
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_dersler_hoca
    ON public.dersler (hoca_id);

-- 4. Regresyon düzeltmesi: eski (ders_id, ogrenci_id, tarih) tekillik kısıtını kaldır,
--    oturum bazlı (oturum_id, ogrenci_id) tekillik kısıtının varlığını doğrula
ALTER TABLE public.yoklama
    DROP CONSTRAINT IF EXISTS tekrar_kayit_onleme;

DROP INDEX IF EXISTS public.tekrar_kayit_onleme;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conrelid = 'public.yoklama'::regclass
          AND conname = 'uk_oturum_ogrenci'
    ) THEN
        ALTER TABLE public.yoklama
            ADD CONSTRAINT uk_oturum_ogrenci UNIQUE (oturum_id, ogrenci_id);
    END IF;
END $$;

COMMIT;
