package com.pomegranate.service;

import com.pomegranate.dto.YoklamaSahipDto;
import com.pomegranate.entity.Ders;
import com.pomegranate.entity.Hoca;
import com.pomegranate.entity.YoklamaOturumu;
import com.pomegranate.exception.GecersizIstekException;
import com.pomegranate.exception.KayitBulunamadiException;
import com.pomegranate.exception.KimlikDogrulamaException;
import com.pomegranate.exception.YetkisizErisimException;
import com.pomegranate.repository.DersRepository;
import com.pomegranate.repository.YoklamaOturumuRepository;
import com.pomegranate.repository.YoklamaRepository;
import com.pomegranate.security.AktifKullanici;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.Objects;

@Service
@Transactional(readOnly = true)
public class YetkiServisi {

    private final DersRepository dersRepository;
    private final YoklamaOturumuRepository yoklamaOturumuRepository;
    private final YoklamaRepository yoklamaRepository;

    public YetkiServisi(DersRepository dersRepository,
                        YoklamaOturumuRepository yoklamaOturumuRepository,
                        YoklamaRepository yoklamaRepository) {
        this.dersRepository = dersRepository;
        this.yoklamaOturumuRepository = yoklamaOturumuRepository;
        this.yoklamaRepository = yoklamaRepository;
    }

    public AktifKullanici aktifKullanici() {
        Authentication auth = SecurityContextHolder.getContext().getAuthentication();
        if (auth == null || !auth.isAuthenticated() || !(auth.getPrincipal() instanceof AktifKullanici ak)) {
            throw new KimlikDogrulamaException("Bu işlem için giriş yapmanız gerekiyor.");
        }
        return ak;
    }

    public boolean adminMi() {
        return aktifKullanici().isAdmin();
    }

    public void adminZorunlu() {
        if (!adminMi()) {
            throw new YetkisizErisimException("Bu işlem yalnızca ADMIN yetkisine sahip kullanıcılar tarafından yapılabilir.");
        }
    }

    /**
     * Dersin varlığını (yoksa 404) ve giriş yapan hocaya ait olduğunu (değilse veya sahipsizse 403) doğrular.
     * ADMIN tüm derslere erişebilir.
     */
    public Ders dersErisimKontrol(Integer dersId) {
        if (dersId == null) {
            throw new GecersizIstekException("'dersId' boş olamaz.");
        }
        Ders ders = dersRepository.findByIdWithHoca(dersId)
                .orElseThrow(() -> new KayitBulunamadiException("Ders bulunamadı (ID: " + dersId + ")"));

        AktifKullanici ak = aktifKullanici();
        if (ak.isAdmin()) {
            return ders;
        }

        Hoca sahip = ders.getHoca();
        if (sahip == null) {
            throw new YetkisizErisimException("Bu ders henüz hiçbir öğretmene atanmamış. İşlem yapabilmek için önce dersi üzerinize almalısınız.");
        }
        if (!Objects.equals(sahip.getHocaId(), ak.hocaId())) {
            throw new YetkisizErisimException("Bu derse erişim yetkiniz bulunmuyor.");
        }
        return ders;
    }

    /**
     * Yoklama oturumunun varlığını (yoksa 404) ve bağlı olduğu dersin giriş yapan hocaya ait olduğunu (değilse 403) doğrular.
     */
    public YoklamaOturumu oturumErisimKontrol(Integer oturumId) {
        if (oturumId == null) {
            throw new GecersizIstekException("'oturumId' boş olamaz.");
        }
        YoklamaOturumu oturum = yoklamaOturumuRepository.findByIdWithDers(oturumId)
                .orElseThrow(() -> new KayitBulunamadiException("Yoklama oturumu bulunamadı (ID: " + oturumId + ")"));

        AktifKullanici ak = aktifKullanici();
        if (ak.isAdmin()) {
            return oturum;
        }

        Hoca sahip = oturum.getDers().getHoca();
        if (sahip == null || !Objects.equals(sahip.getHocaId(), ak.hocaId())) {
            throw new YetkisizErisimException("Bu yoklama oturumuna erişim yetkiniz bulunmuyor.");
        }
        return oturum;
    }

    /**
     * Tekil yoklama kaydının varlığını (yoksa 404) ve bağlı olduğu dersin giriş yapan hocaya ait olduğunu (değilse 403) doğrular.
     */
    public void yoklamaKaydiErisimKontrol(Integer yoklamaId) {
        if (yoklamaId == null) {
            throw new GecersizIstekException("'yoklamaId' boş olamaz.");
        }
        YoklamaSahipDto bilgi = yoklamaRepository.findSahipBilgisiByYoklamaId(yoklamaId)
                .orElseThrow(() -> new KayitBulunamadiException("Yoklama kaydı bulunamadı (ID: " + yoklamaId + ")"));

        AktifKullanici ak = aktifKullanici();
        if (ak.isAdmin()) {
            return;
        }

        if (bilgi.hocaId() == null || !Objects.equals(bilgi.hocaId(), ak.hocaId())) {
            throw new YetkisizErisimException("Bu yoklama kaydı üzerinde işlem yapma yetkiniz bulunmuyor.");
        }
    }
}
