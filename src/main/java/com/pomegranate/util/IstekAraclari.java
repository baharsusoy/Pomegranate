package com.pomegranate.util;

import com.pomegranate.dto.TopluYoklamaKalemi;
import com.pomegranate.exception.GecersizIstekException;

import java.time.*;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

public final class IstekAraclari {

    public static final ZoneId ISTANBUL_ZONE = ZoneId.of("Europe/Istanbul");

    private IstekAraclari() {
    }

    public static void govdeKontrol(Map<?, ?> body) {
        if (body == null) {
            throw new GecersizIstekException("İstek gövdesi boş olamaz.");
        }
    }

    public static Integer zorunluInt(Map<?, ?> body, String alanAdi) {
        govdeKontrol(body);
        Object raw = body.get(alanAdi);
        if (raw == null) {
            throw new GecersizIstekException("'" + alanAdi + "' alanı zorunludur.");
        }
        if (raw instanceof Number n) {
            long val = n.longValue();
            if (val < Integer.MIN_VALUE || val > Integer.MAX_VALUE) {
                throw new GecersizIstekException("'" + alanAdi + "' değeri geçerli aralıkta değil.");
            }
            return (int) val;
        }
        if (raw instanceof String s) {
            String temiz = s.trim();
            if (temiz.isEmpty()) {
                throw new GecersizIstekException("'" + alanAdi + "' alanı boş olamaz.");
            }
            try {
                return Integer.parseInt(temiz);
            } catch (NumberFormatException ex) {
                throw new GecersizIstekException("'" + alanAdi + "' sayısal bir değer olmalıdır: " + temiz);
            }
        }
        throw new GecersizIstekException("'" + alanAdi + "' alanı geçersiz tipte.");
    }

    public static String zorunluMetin(Map<?, ?> body, String alanAdi) {
        govdeKontrol(body);
        String deger = opsiyonelMetin(body, alanAdi);
        if (deger == null || deger.isEmpty()) {
            throw new GecersizIstekException("'" + alanAdi + "' alanı zorunludur ve boş bırakılamaz.");
        }
        return deger;
    }

    public static String opsiyonelMetin(Map<?, ?> body, String alanAdi) {
        if (body == null) {
            return null;
        }
        Object raw = body.get(alanAdi);
        if (raw == null) {
            return null;
        }
        String s = String.valueOf(raw).trim();
        return s.isEmpty() ? null : s;
    }

    public static boolean opsiyonelBoolean(Map<?, ?> body, String alanAdi, boolean varsayilan) {
        if (body == null || !body.containsKey(alanAdi) || body.get(alanAdi) == null) {
            return varsayilan;
        }
        Object raw = body.get(alanAdi);
        if (raw instanceof Boolean b) {
            return b;
        }
        String s = String.valueOf(raw).trim().toLowerCase();
        if ("true".equals(s) || "1".equals(s)) {
            return true;
        }
        if ("false".equals(s) || "0".equals(s)) {
            return false;
        }
        throw new GecersizIstekException("'" + alanAdi + "' alanı boolean (true/false) olmalıdır.");
    }

    public static LocalDate opsiyonelTarih(Map<?, ?> body, String alanAdi, LocalDate varsayilan) {
        String s = opsiyonelMetin(body, alanAdi);
        if (s == null) {
            return varsayilan;
        }
        try {
            return LocalDate.parse(s);
        } catch (DateTimeParseException ex) {
            throw new GecersizIstekException("'" + alanAdi + "' geçerli bir tarih olmalıdır (YYYY-MM-DD): " + s);
        }
    }

    /**
     * ISO-8601 zaman bilgisini Europe/Istanbul saat dilimine normalize eder.
     * Hem offset içeren ("2026-12-06T14:20:00+03:00", "...Z") hem de mobil Dart DateTime.toIso8601String()
     * tarafından üretilen yerel ("2026-12-06T14:20:00.123456") formatları destekler.
     */
    public static OffsetDateTime opsiyonelZaman(Object raw, String alanAdi) {
        if (raw == null) {
            return null;
        }
        String s = String.valueOf(raw).trim();
        if (s.isEmpty()) {
            return null;
        }
        try {
            return OffsetDateTime.parse(s).atZoneSameInstant(ISTANBUL_ZONE).toOffsetDateTime();
        } catch (DateTimeParseException ignored) {
            // Offset yoksa Europe/Istanbul yerel zamanı olarak yorumla
        }
        try {
            return LocalDateTime.parse(s).atZone(ISTANBUL_ZONE).toOffsetDateTime();
        } catch (DateTimeParseException ex) {
            throw new GecersizIstekException("'" + alanAdi + "' geçerli bir ISO-8601 zaman formatında olmalıdır: " + s);
        }
    }

    public static Integer opsiyonelInt(Map<?, ?> body, String alanAdi) {
        if (body == null || !body.containsKey(alanAdi) || body.get(alanAdi) == null) {
            return null;
        }
        String str = String.valueOf(body.get(alanAdi)).trim();
        if (str.isEmpty()) {
            return null;
        }
        return zorunluInt(body, alanAdi);
    }

    public static List<Integer> opsiyonelIntListesi(Map<?, ?> body, String alanAdi) {
        if (body == null || !body.containsKey(alanAdi) || body.get(alanAdi) == null) {
            return List.of();
        }
        Object raw = body.get(alanAdi);
        if (!(raw instanceof List<?> list)) {
            throw new GecersizIstekException("'" + alanAdi + "' bir JSON dizisi (array) olmalıdır.");
        }
        List<Integer> sonuc = new ArrayList<>(list.size());
        for (Object item : list) {
            if (item == null) {
                continue;
            }
            if (item instanceof Number n) {
                sonuc.add(n.intValue());
            } else {
                String temiz = String.valueOf(item).trim();
                if (!temiz.isEmpty()) {
                    try {
                        sonuc.add(Integer.parseInt(temiz));
                    } catch (NumberFormatException ex) {
                        throw new GecersizIstekException("'" + alanAdi + "' içinde geçersiz sayısal değer: " + temiz);
                    }
                }
            }
        }
        return sonuc;
    }

    public static List<String> metinListesi(Map<?, ?> body, String alanAdi, boolean zorunlu) {
        govdeKontrol(body);
        Object raw = body.get(alanAdi);
        if (raw == null) {
            if (zorunlu) {
                throw new GecersizIstekException("'" + alanAdi + "' listesi zorunludur.");
            }
            return List.of();
        }
        if (!(raw instanceof List<?> list)) {
            throw new GecersizIstekException("'" + alanAdi + "' bir JSON dizisi (array) olmalıdır.");
        }
        List<String> sonuc = new ArrayList<>(list.size());
        for (Object item : list) {
            if (item == null) {
                continue;
            }
            String temiz = String.valueOf(item).trim();
            if (!temiz.isEmpty()) {
                sonuc.add(temiz);
            }
        }
        return sonuc;
    }

    /**
     * Hem {"ogrenciNoListesi": ["220101011", ...], "zaman"?: "..."}
     * hem de {"kayitlar": [{"ogrenciNo": "220101011", "zaman"?: "..."}, ...]}
     * gövde yapılarını güvenli şekilde okur.
     */
    public static List<TopluYoklamaKalemi> topluYoklamaKalemleriniOku(Map<?, ?> body) {
        govdeKontrol(body);
        OffsetDateTime ortakZaman = opsiyonelZaman(body.get("zaman"), "zaman");

        Object kayitlarRaw = body.get("kayitlar");
        if (kayitlarRaw != null) {
            if (!(kayitlarRaw instanceof List<?> kayitList)) {
                throw new GecersizIstekException("'kayitlar' alanı bir JSON dizisi olmalıdır.");
            }
            List<TopluYoklamaKalemi> kalemler = new ArrayList<>(kayitList.size());
            for (Object elem : kayitList) {
                if (elem instanceof Map<?, ?> m) {
                    String no = zorunluMetin(m, "ogrenciNo");
                    OffsetDateTime z = m.containsKey("zaman") && m.get("zaman") != null
                            ? opsiyonelZaman(m.get("zaman"), "zaman")
                            : ortakZaman;
                    kalemler.add(new TopluYoklamaKalemi(no, z));
                } else if (elem != null) {
                    String no = String.valueOf(elem).trim();
                    if (!no.isEmpty()) {
                        kalemler.add(new TopluYoklamaKalemi(no, ortakZaman));
                    }
                }
            }
            return kalemler;
        }

        if (body.containsKey("ogrenciNoListesi")) {
            List<String> nolar = metinListesi(body, "ogrenciNoListesi", false);
            List<TopluYoklamaKalemi> kalemler = new ArrayList<>(nolar.size());
            for (String no : nolar) {
                kalemler.add(new TopluYoklamaKalemi(no, ortakZaman));
            }
            return kalemler;
        }

        throw new GecersizIstekException("İstek gövdesinde 'kayitlar' veya 'ogrenciNoListesi' alanlarından biri bulunmalıdır.");
    }
}
