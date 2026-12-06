-- ============================================================================
-- Pomegranate V2 Migration: Oturum (Session) Bazlı Yoklama Mimarisi
--
-- GÜVENLİK GARANTİSİ:
-- 1. Tüm işlemler tek bir transaction (BEGIN ... COMMIT) içinde çalışır;
--    herhangi bir adımda hata oluşursa veritabanı tamamen eski haline döner.
-- 2. `ogrenciler` tablosuna ve `ogrenci_yuz_veri` sütununa HİÇBİR ŞEKİLDE
--    dokunulmaz (hiçbir ALTER / UPDATE / DELETE yapılmaz).
-- 3. Mevcut tüm `yoklama`, `dersler` ve `ders_ogrenci` verileri korunur;
--    mevcut yoklama kayıtları (ders_id, tarih) bazında otomatik oluşturulan
--    CLOSED oturumlara bağlanır.
-- 4. Tekrar çalıştırılabilir (idempotent) yapıda tasarlanmıştır.
-- ============================================================================

BEGIN;

SET LOCAL client_encoding = 'UTF8';
SET LOCAL TIME ZONE 'Europe/Istanbul';

-- 1. yoklama_oturumlari tablosunu oluştur
CREATE TABLE IF NOT EXISTS public.yoklama_oturumlari (
    oturum_id         SERIAL PRIMARY KEY,
    ders_id           INTEGER NOT NULL,
    tarih             DATE NOT NULL,
    baslik            VARCHAR(150),
    aciklama          TEXT,
    durum             VARCHAR(20) NOT NULL DEFAULT 'OPEN',
    olusturma_zamani TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    kapanis_zamani   TIMESTAMPTZ,
    CONSTRAINT chk_oturum_durum CHECK (durum IN ('OPEN', 'CLOSED')),
    CONSTRAINT fk_oturum_ders FOREIGN KEY (ders_id)
        REFERENCES public.dersler(ders_id) ON DELETE CASCADE
);

-- Ders başına aynı anda yalnızca TEK açık (OPEN) oturum olabilsin (Partial Unique Index)
CREATE UNIQUE INDEX IF NOT EXISTS uk_ders_tek_acik_oturum
    ON public.yoklama_oturumlari (ders_id)
    WHERE durum = 'OPEN';

CREATE INDEX IF NOT EXISTS idx_oturum_ders_tarih
    ON public.yoklama_oturumlari (ders_id, tarih DESC, oturum_id DESC);

-- 2. yoklama tablosuna yeni sütunları veri kaybı olmadan ekle
ALTER TABLE public.yoklama
    ADD COLUMN IF NOT EXISTS oturum_id INTEGER;

ALTER TABLE public.yoklama
    ADD COLUMN IF NOT EXISTS kayit_zamani TIMESTAMPTZ;

ALTER TABLE public.yoklama
    ADD COLUMN IF NOT EXISTS kaynak VARCHAR(20);

-- 3. Mevcut yoklama kayıtları için (ders_id, tarih) bazında geçmiş oturumları oluştur
INSERT INTO public.yoklama_oturumlari (ders_id, tarih, baslik, aciklama, durum, olusturma_zamani, kapanis_zamani)
SELECT DISTINCT
    y.ders_id,
    y.tarih,
    'Aktarılan Yoklama (' || to_char(y.tarih, 'DD.MM.YYYY') || ')',
    'Oturum mimarisine geçişte mevcut yoklama kayıtlarından otomatik oluşturuldu.',
    'CLOSED',
    (y.tarih::timestamp + interval '9 hours') AT TIME ZONE 'Europe/Istanbul',
    (y.tarih::timestamp + interval '17 hours') AT TIME ZONE 'Europe/Istanbul'
FROM public.yoklama y
WHERE y.oturum_id IS NULL
  AND NOT EXISTS (
      SELECT 1
      FROM public.yoklama_oturumlari o
      WHERE o.ders_id = y.ders_id
        AND o.tarih = y.tarih
  )
ORDER BY y.tarih ASC, y.ders_id ASC;

-- 4. Mevcut yoklama satırlarını ilgili oturumlara bağla ve yeni alanları doldur
UPDATE public.yoklama y
SET oturum_id = sub.oturum_id
FROM (
    SELECT ders_id, tarih, MIN(oturum_id) AS oturum_id
    FROM public.yoklama_oturumlari
    GROUP BY ders_id, tarih
) sub
WHERE y.oturum_id IS NULL
  AND y.ders_id = sub.ders_id
  AND y.tarih = sub.tarih;

UPDATE public.yoklama
SET kayit_zamani = (tarih::timestamp + interval '9 hours') AT TIME ZONE 'Europe/Istanbul'
WHERE kayit_zamani IS NULL;

UPDATE public.yoklama
SET kaynak = 'CANLI'
WHERE kaynak IS NULL;

-- 5. Doğrulama: Bağlanmamış hiçbir yoklama satırı kalmadığından emin ol
DO $$
DECLARE
    bos_sayisi BIGINT;
BEGIN
    SELECT COUNT(*) INTO bos_sayisi FROM public.yoklama WHERE oturum_id IS NULL;
    IF bos_sayisi > 0 THEN
        RAISE EXCEPTION 'Migration durduruldu: oturum_id degeri NULL kalan % yoklama kaydi var!', bos_sayisi;
    END IF;
END $$;

-- 6. NOT NULL ve DEFAULT kısıtlarını uygula
ALTER TABLE public.yoklama
    ALTER COLUMN oturum_id SET NOT NULL;

ALTER TABLE public.yoklama
    ALTER COLUMN kayit_zamani SET DEFAULT CURRENT_TIMESTAMP,
    ALTER COLUMN kayit_zamani SET NOT NULL;

ALTER TABLE public.yoklama
    ALTER COLUMN kaynak SET DEFAULT 'CANLI',
    ALTER COLUMN kaynak SET NOT NULL;

-- 7. Eski (ders_id, ogrenci_id, tarih) UNIQUE kısıtını kaldır, yeni (oturum_id, ogrenci_id) UNIQUE kısıtını ekle
ALTER TABLE public.yoklama
    DROP CONSTRAINT IF EXISTS tekrar_kayit_onleme;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.yoklama'::regclass
          AND conname = 'uk_oturum_ogrenci'
    ) THEN
        ALTER TABLE public.yoklama
            ADD CONSTRAINT uk_oturum_ogrenci UNIQUE (oturum_id, ogrenci_id);
    END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_yoklama_ders_tarih
    ON public.yoklama (ders_id, tarih);

CREATE INDEX IF NOT EXISTS idx_yoklama_ogrenci
    ON public.yoklama (ogrenci_id);

-- 8. dersler.ders_kodu için UNIQUE kısıtı ekle
DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.dersler'::regclass
          AND contype = 'u'
    ) THEN
        ALTER TABLE public.dersler
            ADD CONSTRAINT uk_dersler_ders_kodu UNIQUE (ders_kodu);
    END IF;
END $$;

-- 9. Foreign Key kısıtlarını ON DELETE CASCADE ile güvenli şekilde güncelle
--    (ogrenciler ve dersler tablolarındaki veriye dokunulmaz, sadece alt tabloların FK kuralı güncellenir)
DO $$
DECLARE
    r RECORD;
BEGIN
    -- yoklama ve ders_ogrenci üzerindeki CASCADE olmayan mevcut FK'leri kaldır
    FOR r IN
        SELECT c.conrelid::regclass::text AS tablo, c.conname
        FROM pg_constraint c
        WHERE c.contype = 'f'
          AND c.connamespace = 'public'::regnamespace
          AND c.conrelid IN ('public.yoklama'::regclass, 'public.ders_ogrenci'::regclass)
          AND c.confdeltype <> 'c'
    LOOP
        EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I', r.tablo, r.conname);
    END LOOP;

    -- yoklama -> yoklama_oturumlari (ON DELETE CASCADE)
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.yoklama'::regclass AND conname = 'fk_yoklama_oturum'
    ) THEN
        ALTER TABLE public.yoklama
            ADD CONSTRAINT fk_yoklama_oturum
            FOREIGN KEY (oturum_id) REFERENCES public.yoklama_oturumlari(oturum_id) ON DELETE CASCADE;
    END IF;

    -- yoklama -> dersler (ON DELETE CASCADE)
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.yoklama'::regclass
          AND contype = 'f'
          AND confrelid = 'public.dersler'::regclass
    ) THEN
        ALTER TABLE public.yoklama
            ADD CONSTRAINT fk_yoklama_ders
            FOREIGN KEY (ders_id) REFERENCES public.dersler(ders_id) ON DELETE CASCADE;
    END IF;

    -- yoklama -> ogrenciler (ON DELETE CASCADE)
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.yoklama'::regclass
          AND contype = 'f'
          AND confrelid = 'public.ogrenciler'::regclass
    ) THEN
        ALTER TABLE public.yoklama
            ADD CONSTRAINT fk_yoklama_ogrenci
            FOREIGN KEY (ogrenci_id) REFERENCES public.ogrenciler(ogrenci_id) ON DELETE CASCADE;
    END IF;

    -- ders_ogrenci -> dersler (ON DELETE CASCADE)
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.ders_ogrenci'::regclass
          AND contype = 'f'
          AND confrelid = 'public.dersler'::regclass
    ) THEN
        ALTER TABLE public.ders_ogrenci
            ADD CONSTRAINT fk_ders_ogrenci_ders
            FOREIGN KEY (ders_id) REFERENCES public.dersler(ders_id) ON DELETE CASCADE;
    END IF;

    -- ders_ogrenci -> ogrenciler (ON DELETE CASCADE)
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'public.ders_ogrenci'::regclass
          AND contype = 'f'
          AND confrelid = 'public.ogrenciler'::regclass
    ) THEN
        ALTER TABLE public.ders_ogrenci
            ADD CONSTRAINT fk_ders_ogrenci_ogrenci
            FOREIGN KEY (ogrenci_id) REFERENCES public.ogrenciler(ogrenci_id) ON DELETE CASCADE;
    END IF;
END $$;

COMMIT;
