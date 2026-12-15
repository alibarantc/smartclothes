# SmartClothes 👕✨

<div align="center">

![Flutter](https://img.shields.io/badge/Flutter-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-0175C2?style=for-the-badge&logo=dart&logoColor=white)
![Firebase](https://img.shields.io/badge/Firebase-FFCA28?style=for-the-badge&logo=firebase&logoColor=black)
![Status](https://img.shields.io/badge/Status-In%20Development-yellow?style=for-the-badge)
![License](https://img.shields.io/badge/License-MIT-green?style=for-the-badge)

**Dolabını Tanıyan, Tarzını Öğrenen Kişiselleştirilmiş Mobil Stil Asistanı**

<p align="center">
  <a href="#-proje-hakkında">Proje Hakkında</a> •
  <a href="#-temel-özellikler">Temel Özellikler</a> •
  <a href="#-sistem-mimarisi-ve-teknoloji">Teknoloji Altyapısı</a> •
  <a href="#-veri-modeli">Veri Modeli</a> •
  <a href="#-yol-haritası">Yol Haritası</a> •
  <a href="#-katkıda-bulunma">Katkıda Bulunma</a>
</p>

</div>

---

## 📖 Proje Hakkında

**SmartClothes**, *"Bugün ne giysem?"* ikilemine son vermek amacıyla geliştirilen yapay zekâ ve kural destekli bir mobil stil asistanıdır. Kullanıcının sahip olduğu gerçek gardırop verilerini, temizlik durumunu, stil profilini ve anlık hava koşullarını harmanlayarak nokta atışı kombinler üretir.

> [!NOTE]
> **Proje Durumu:** 🟡 Aktif Geliştirme. Kimlik doğrulama, stil profili, dijital gardırop, temiz/kirli takibi, canlı hava durumu (konum veya manuel şehir), havaya duyarlı, kural tabanlı kişiselleştirilmiş kombin önerileri ile kaydedilen kombinler, favoriler, manuel kombin oluşturma, "Bugün Giydim", kullanım geçmişi, kullanım istatistikleri, Stil Kutusu'nun eksik parça analizi, alışveriş asistanı (doğrulanmış mağaza arama bağlantıları, alışveriş listesi, aylık bütçe) ve yerel hatırlatma bildirimleri (günlük kombin, çamaşır, uzun süredir giyilmeyen parçalar) çalışır durumda. Canlı ürün/fiyat verisi, fiyat karşılaştırması ve uygulama içi satın alma yoktur; aşağıdaki özellik listesi hedeflenen ürünü tanımlar. Güncel durum için [Yol Haritası](#-yol-haritası) bölümüne bakın.

### 💡 Neden SmartClothes?
- **Gerçekçi Öneriler:** İnternetten rastgele kıyafetler değil, **sadece dolabınızdaki temiz parçalarla** oluşturulan kombinler.
- **Dinamik Hava Uyumu:** Konum bazlı gerçek zamanlı hava durumu analizi.
- **Akıllı Eksik Tespiti:** Gardırobunuzu tamamlayacak parçalar için akıllı alışveriş ve marka yönlendirmeleri (*Stil Kutusu*).

---

## ✨ Temel Özellikler

### 1. Kişisel Stil Profili (40 Kombinlik Başlangıç Kataloğu)
- İlk açılışta kullanıcının beğenisine sunulan 40 farklı tarzda referans kombin.
- Kullanıcı en az **5 kombin** seçerek kendi stil DNA'sını oluşturur.
- Zamanla verilen beğeni/beğenmeme geri bildirimleriyle öneri motoru kullanıcının tarzını daha iyi öğrenir.

### 2. Dijital Gardırop Yönetimi
- **Görsel Ekleme:** Kamera veya galeriden fotoğraf yükleme.
- **Detaylı Etiketleme:** Kategori (üst, alt, dış giyim, ayakkabı, aksesuar), renk, kesim, mevsim ve kullanım amacı.
- **Hızlı Arama & Filtreleme:** Dolaptaki tüm parçalara anında erişim.
- **Manuel Kombin Tasarımı:** Kullanıcının kendi tasarladığı favori kombinleri kaydetme.

### 3. Otomatik ve Hassas Hava Durumu
- Konum izniyle anlık sıcaklık ve hava durumu bilgisi otomatik çekilir.
- İzin verilmemesi durumunda manuel şehir/bölge seçimi alternatifi sunulur.
- Kombin motoru hava koşullarına uygun kıyafet katmanlarını (örn. yağmurlu, karlı, rüzgarlı) filtreler.

### 4. Temiz / Kirli Kıyafet Takibi 🧺
- **Durum Yönetimi:** Her kıyafet **Temiz** veya **Kirli** statüsünde tutulur.
- **Akıllı Filtre:** Kirli kıyafetler gardıropta listelenir fakat **otomatik kombin önerilerine dahil edilmez**.
- **Kirli Sepeti:** Çamaşır yıkama sonrasında kıyafetler tek tıkla topluca temiz durumuna geçirilebilir.
- **"Bugün Giydim" Modu:** Öneri kartlarından, kayıtlı/favori kombinlerden, Ana Sayfa'dan veya tek bir parçanın detayından giyilen kombin kaydedilir; seçilen parçalar kirli sepetine taşınır ve işlem "Geri Al" ile geri alınabilir.
- **Kullanım Geçmişi ve İstatistikler:** Liste ve aylık takvim görünümü, filtreler (son 7/30 gün, bu ay, tarih aralığı, parça, kombin), parça başına giyilme sayısı, en çok/az giyilenler ve dolap kullanım oranı ([docs](docs/wear-history.md)).

### 5. Kombin Öneri Motoru
Öneri algoritması aşağıdaki çok katmanlı matrisi baz alır:

| Parametre | Açıklama |
| :--- | :--- |
| **Stil Uyumu** | Kullanıcının stil profili ve geçmiş beğenileri |
| **Mevcut Dolap** | Yalnızca kullanıcının fiziksel olarak sahip olduğu parçalar |
| **Temizlik Durumu** | Yalnızca `Temiz` statüsündeki kıyafetler |
| **Kullanım Geçmişi** | Bugün/dün giyilen kombin geriye, uzun süredir giyilmeyen parçalar öne çıkar |
| **Hava Koşulları** | Güncel sıcaklık, yağış ve mevsim filtreleri |
| **Renk & Kesim Uyumu** | Kontrast ve tamamlayıcı renk teorisine dayalı eşleşmeler |
| **Etkinlik / Bağlam** | Günlük, iş/ofis, spor, okul, akşam yemeği vb. |

### 6. Stil Kutusu (Eksik Parça & Alışveriş Rehberi) 📬
- Gardırobun eksik kalan anahtar parçalarını (örneğin: *"Kombinlerinizi tamamlayacak temel bir beyaz basic tişört bulunamadı"*) analiz eder. ✅ *Eksik parça analizi, kombin potansiyeli ("Beyaz basic tişört ile 8 yeni kombin oluşturabilirsin"), benzer parça tespiti, açıklanabilir 0–100 puan ve istek listesi tamamlandı ([docs](docs/style-box.md)).*
- **Sıklık:** İlk analizde 5–10 öneri; sonrasında haftada 1–2 anlamlı öneri sunulur.
- **Alışveriş Asistanı:** Öneriden mağazanın kendi arama sayfasına güvenli yönlendirme (Trendyol, Hepsiburada, Amazon TR, LC Waikiki, Koton, Zara, H&M, adidas; doğrulanamayanlarda yalnızca ana sayfa), tek alışveriş listesi, hedef fiyat, aylık bütçe (kuruş hassasiyetinde) ve satın alınan ürünü gardıroba ekleme. ✅ *([docs](docs/shopping-assistant.md))* Uygulama ürün, fiyat, indirim veya stok göstermez; canlı ürün API'si, fiyat karşılaştırması ve affiliate/iş ortaklığı yoktur.

---

## 📱 Tasarlanan Uygulama Ekranları

```
┌────────────────────────────────────────────────────────┐
│                   SmartClothes UI Flow                 │
├───────────────────┬────────────────────────────────────┤
│ 1. Onboarding     │ Karşılama ve ürün tanıtım akışı    │
│ 2. Stil Seçimi    │ 40 kombinlik onboarding anketi     │
│ 3. Ana Sayfa      │ Hava durumu, günün kombini, bildirim│
│ 4. Dolabım        │ Dijital gardırop ve filtreleme     │
│ 5. Kıyafet Ekle   │ Fotoğraf çekme / detay formu       │
│ 6. Öneri Motoru   │ Otomatik üretilen günün kombinleri │
│ 7. Kirli Sepeti   │ Çamaşır ve temizlik takibi         │
│ 8. Stil Kutusu    │ Eksik parça analizleri ve öneriler │
│ 9. Profil         │ Bütçe, stil ve hesap ayarları      │
└───────────────────┴────────────────────────────────────┘
```

---

## 🛠️ Sistem Mimarisi ve Teknoloji

| Katman | Teknoloji / Kütüphane | Rolü |
| :--- | :--- | :--- |
| **Mobil Framework** | [Flutter](https://flutter.dev) (Dart) | Çapraz platform (iOS & Android) mobil arayüz |
| **Kimlik Doğrulama** | [Firebase Auth](https://firebase.google.com) | E-posta ve sosyal giriş altyapısı |
| **Veritabanı** | [Cloud Firestore](https://firebase.google.com/docs/firestore) | NoSQL gerçek zamanlı veri depolama |
| **Medya Depolama** | [Firebase Storage](https://firebase.google.com/docs/storage) | Kıyafet fotoğraflarının güvenli saklanması |
| **Durum Yönetimi** | Flutter `ChangeNotifier` / `StatefulWidget` | Uygulama içi durum yönetimi |
| **Konum & Çevre** | [Geolocator](https://pub.dev/packages/geolocator) | Yalnızca uygulama açıkken, yaklaşık konum |
| **Hava Durumu API** | [Open-Meteo](https://open-meteo.com) (CC BY 4.0) | Anahtarsız canlı hava ve şehir arama |

---

## 🗃️ Veri Modeli Taslağı

```mermaid
erDiagram
    USERS ||--o{ CLOTHES : owns
    USERS ||--o{ OUTFITS : creates
    USERS ||--o{ FEEDBACK : gives
    USERS ||--o{ SHOPPING_LIST : saves
    USERS ||--o{ WEAR_HISTORY : records
    CLOTHES ||--o{ OUTFIT_ITEMS : includes
    OUTFITS ||--o{ OUTFIT_ITEMS : contains

    USERS {
        string uid PK
        string email
        string display_name
        map style_profile
        string budget_tier
    }

    CLOTHES {
        string id PK
        string user_id FK
        string category
        string subcategory
        string color
        string season
        string image_url
        boolean is_clean
    }

    OUTFITS {
        string id PK
        string user_id FK
        array clothes_ids
        string context
        timestamp created_at
    }
```

---

## 🗺️ Yol Haritası

- [x] **Aşama 1:** Ürün gereksinim dokümanı ve kapsam belirleme
- [x] **Aşama 2:** Flutter proje iskeletinin, tema ve temel navigasyonun kurulması
- [x] **Aşama 3:** Firebase Authentication ve Firestore veri tabanı entegrasyonu
- [x] **Aşama 4:** 40 kombinlik stil onboarding modülü ve stil profili
- [x] **Aşama 5:** Dijital gardırop, fotoğraf yükleme ve Temiz/Kirli takibi
- [x] **Aşama 6:** Konum servisleri, hava durumu API ve kural tabanlı kombin motoru
  - [x] Temiz kıyafetlerden kural tabanlı kombin önerisi ([docs](docs/outfit-recommendations.md))
  - [x] Stil profiline göre kişiselleştirilmiş sıralama ([docs](docs/outfit-personalization.md))
  - [x] Konum servisi, Open-Meteo hava durumu, manuel şehir seçimi ve havaya duyarlı puanlama ([docs](docs/weather-integration.md))
  - [x] Kaydedilen kombinler, favoriler ve manuel kombin oluşturma ([docs](docs/saved-outfits.md))
  - [x] "Bugün Giydim", kullanım geçmişi ve gardırop kullanım istatistikleri ([docs](docs/wear-history.md))
- [ ] **Aşama 7:** Stil Kutusu & Akıllı eksik parça öneri modülü
  - [x] Eksik parça analizi, kombin potansiyeli, kişiselleştirilmiş puanlama ve istek listesi ([docs](docs/style-box.md))
  - [x] Mağaza arama yönlendirmeleri, alışveriş listesi, bütçe ve satın alma → gardırop akışı ([docs](docs/shopping-assistant.md))
  - [ ] Canlı ürün/fiyat verisi ve fiyat karşılaştırması (resmî API veya iş ortaklığı olmadan yapılmayacak)
- [ ] **Aşama 8:** UI/UX cila, testler ve MVP sürümü
  - [x] Yerel bildirimler: günlük kombin, çamaşır ve kullanılmayan parça hatırlatmaları ([docs](docs/notifications.md))
  - [x] Tasarım yenilemesi: krem/kömür/zeytin yeşili tema, ortak bileşenler, Ana Sayfa'da günün kombini, fotoğraflı dolap ve kombin kartları, erişilebilirlik testleri ([docs](docs/design-system.md))
  - [x] Hesap izolasyonu denetimi (Firestore + Storage kural testleri, hesap değişiminde geç gelen sonuçlar) ve ölçümlü performans iyileştirmeleri ([docs](docs/performance-and-account-isolation.md))
  - [ ] 0.1.0 MVP yayın adayı: yapılandırma ve CI çıktıları hazır; uygulama kimliği, imzalama, hesap silme ve cihaz testleri bekliyor ([kontrol listesi](docs/mvp-release-checklist.md), [CHANGELOG](CHANGELOG.md))
  - [ ] Uzaktan (push) bildirimler — kapsam dışı

---

## 🚀 Başlarken (Geliştirici Kurulumu)

> Firestore ve Storage güvenlik kuralı testleri Firebase Emulator üzerinde çalışır: `cd firestore-tests && npm ci && npm test` (Node 20+ ve Java 21 gerekir). Ayrıntılar: [docs/saved-outfits.md](docs/saved-outfits.md).

Projeyi yerel ortamda çalıştırmak için:

### Gereksinimler
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (>= 3.0.0)
- [Dart SDK](https://dart.dev/get-dart)
- Android Studio / VS Code & Flutter Eklentileri

### Kurulum Adımları
```bash
# 1. Repoyu klonlayın
git clone https://github.com/alibarantc/smartclothes.git

# 2. Proje dizinine girin
cd smartclothes

# 3. Bağımlılıkları yükleyin
flutter pub get

# 4. (İsteğe bağlı) Firebase kurulumunu tamamlayın
# Detaylı rehber: docs/firebase-setup.md

# 5. Uygulamayı çalıştırın
flutter run
```

---

## 🤝 Katkıda Bulunma

1. Bu depoyu forklayın (`Fork`).
2. Özellik dalınızı oluşturun (`git checkout -b feature/YeniOzellik`).
3. Değişikliklerinizi commit'leyin (`git commit -m 'feat: Yeni özellik eklendi'`).
4. Dalınıza push yapın (`git push origin feature/YeniOzellik`).
5. Bir **Pull Request** açın.

---

## 📄 Lisans

Bu proje [MIT Lisansı](LICENSE) altında lisanslanmıştır.

<div align="center">
<sub>SmartClothes — Dolabını tanır, tarzını öğrenir. ✨</sub>
</div>
