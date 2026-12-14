# Alışveriş Asistanı (Commit #18)

Stil Kutusu önerilerini gerçek alışverişe bağlar: mağazanın kendi arama
sayfasına güvenli yönlendirme, tek alışveriş listesi, aylık bütçe ve
satın alınan ürünü gardıroba ekleme. Uygulama **ürün, fiyat, indirim, stok
veya yorum göstermez**; yalnızca kullanıcının kendi girdiği “Hedef fiyat”
ve “Satın alma fiyatı” görünür.

## Mimari

```
lib/features/shopping/
  data/retailer_catalog.dart        merkezi mağaza kataloğu
  models/                           retailer, shopping_list_item, shopping_preferences,
                                    shopping_budget, shopping_search_query, shopping_recommendation
  services/
    shopping_query_builder.dart     şablon + açık tercihlerden Türkçe arama metni
    shopping_link_service.dart      RetailerLinkProvider / DirectRetailerLinkProvider,
                                    AffiliateConfiguration (kapalı), dış tarayıcıda açma
    shopping_safety_service.dart    HTTPS + alan adı izin listesi + kişisel veri kontrolü
    retailer_search_service.dart    kategoriye uygun mağazalar, favoriler önce
    shopping_budget_service.dart    kuruş hesapları, TL biçimi, aylık özet
    shopping_priority_service.dart  akıllı öncelik ve değer (kombin/giyim başına maliyet)
  repositories/                     ShoppingRepository, Local…, Firestore…, factory
  controllers/shopping_controller.dart
  presentation/                     asistan, mağaza seçimi, liste, ürün formu,
                                    satın alma, tercihler, ortak widget'lar
```

`ShoppingController` hesaplanan Stil Kutusu sonucunu (`StyleBoxController`)
okur; puanlar ikinci kez hesaplanmaz.

## Mağazalar

Katalog 16 mağaza içerir. Doğrulama 14.12.2026'da yalnızca herkese açık,
arama motorunda dizinlenmiş bağlantılarla yapıldı (scraping yok, logo yok;
kartlarda metin ve genel ikon kullanılır). Hiçbir mağaza için fiyat/renk/
beden filtresi doğrulanmadı, bu yüzden hepsi `false`.

| Mağaza | Bağlantı | Doğrulanan biçim |
|---|---|---|
| Trendyol | Arama | `https://www.trendyol.com/sr?q=…` |
| Hepsiburada | Arama | `https://www.hepsiburada.com/ara?q=…` |
| Amazon TR | Arama | `https://www.amazon.com.tr/s?k=…` |
| LC Waikiki | Arama | `https://www.lcw.com/arama?q=…` |
| Koton | Arama | `https://www.koton.com/list/?search_text=…` |
| Zara | Arama | `https://www.zara.com/tr/en/search?searchTerm=…` (yalnızca İngilizce TR vitrini doğrulandı) |
| H&M | Arama | `https://www2.hm.com/tr_tr/search-results.html?q=…` |
| adidas | Arama | `https://www.adidas.com.tr/tr/search?q=…` |
| DeFacto | Ana sayfa | arama parametresi doğrulanamadı |
| Mavi | Ana sayfa | arama parametresi doğrulanamadı |
| Mango | Ana sayfa | `shop.mango.com/tr/tr` |
| Pull&Bear | Ana sayfa | `www.pullandbear.com/tr/` |
| Bershka | Ana sayfa | `www.bershka.com/tr/` |
| Boyner | Ana sayfa | yalnızca kategori bağlantıları görüldü |
| Nike | Ana sayfa | `www.nike.com/tr/` (arama parametresi yok) |
| Decathlon | **Kapalı** | Türkiye alan adı ve araması doğrulanamadı |

Ana sayfa modunda arama metni kopyalanabilir; kullanıcı mağazada kendisi
arar. Bir mağazanın arama biçimi değişirse yalnızca katalogdaki satır
güncellenir.

## Güvenli bağlantılar

- URL'ler yalnızca `Uri.https(officialDomain, path, {param: metin})` ile
  kurulur; kullanıcı metni asla URL olarak çalıştırılmaz.
- `ShoppingSafetyService` açmadan hemen önce tekrar kontrol eder: `https`,
  katalogdaki tam alan adı (izin listesi), port/kimlik bilgisi/fragment yok.
  `javascript:`, `intent:`, `http:` ve benzeri reddedilir; otomatik
  yönlendirme yoktur.
- URL'de yalnızca arama metni bulunur. UID, e-posta, ad, konum, gardırop
  kimlikleri, fotoğraf adresleri, kullanım geçmişi veya stil profili
  eklenmez.
- Açmadan önce onay penceresi hedef alan adını gösterir ve SmartClothes'un
  mağazanın iş ortağı olmadığını belirtir. Açılamazsa: **Tekrar dene**,
  **Aramayı kopyala**, **Ana sayfayı aç**.
- Android 11+ için `AndroidManifest.xml` içine `https` `VIEW/BROWSABLE`
  `<queries>` eklendi. iOS'ta `https` için `LSApplicationQueriesSchemes`
  gerekmez.

## Arama metni

`ShoppingQueryBuilder` yalnızca şablondaki ad (renk + tür), su geçirmezlik
(dış giyim) ve kullanıcının **açıkça** seçtiği marka, reyon (Kadın/Erkek/
Unisex) ve kalıbı (üst/alt giyim) kullanır. Kumaş vb. bilinmeyen özellik
eklenmez; cinsiyet tahmin edilmez. Metin normalleştirilir (boşluk, kontrol
karakterleri, tekrar eden kelimeler — Türkçe büyük/küçük harf duyarlı) ve
100 karakterde kelime sınırında kesilir. Kullanıcı metni gitmeden önce
düzenleyebilir.

## Tercihler

Hepsi isteğe bağlı: favori mağazalar, tercih edilen/kaçınılan markalar ve
renkler, reyon, üst/alt beden, ayakkabı numarası (XS–XXL, sayısal veya
özel), kalıp, aylık bütçe, ürün başına üst sınır. Beden bilgisi uyum
garantisi değildir.

## Liste (tek liste)

Alışveriş listesi, Commit #17'deki `styleBoxWishlist` kayıtlarının
genişletilmiş hâlidir; paralel bir liste yoktur. Belge kimliği şablon
kimliği ya da elle eklenen ürünler için `manual-<rastgele>`.

Durumlar: İstek listesinde · Araştırılıyor · Satın alındı · Vazgeçildi.
Öncelikler: Yüksek · Normal · Düşük. Ekranda Aktif / Satın alınanlar /
Vazgeçilenler sekmeleri, arama, kategori filtresi ve sıralama (akıllı,
kendi önceliğim, hedef fiyat artan/azalan, en yeni) vardır.

Stil Kutusu ile etkileşim:

- Stil Kutusu'nda "istek listesinde" = durum *İstek listesinde* veya
  *Araştırılıyor*.
- "Bunu istemiyorum" / "Zaten sahibim" yalnızca alışveriş verisi olmayan
  (fiyat, not, satın alma…) kayıtları siler; diğerleri korunur.
- Stil Kutusu'ndan çıkarma satın alınmış kaydı silmez; vazgeçilmiş kayıt
  yeniden eklenince *İstek listesinde* durumuna döner.

## Bütçe ve kuruş hesabı

- Tüm tutarlar **tam sayı kuruş** (`int`) olarak tutulur; varsayılan TRY.
  `"1.250,50"` → `125050`, gösterim `1.250,50 TL`. Negatif, hatalı veya
  10 milyon TL üstü tutar reddedilir.
- Ay, cihazın yerel ayıdır (`yyyy-MM`); ay/yıl geçişleri yerel saate göre.
  O ayın bütçesi (`shoppingBudgets/{yyyy-MM}`) yoksa tercihlerdeki aylık
  bütçe kullanılır.
- Harcanan = bu ay satın alınan, fiyatı girilmiş TRY kayıtları. Planlanan =
  aktif kayıtların hedef fiyatları. İkisi ayrı tutulur; bir satın alma tek
  kayıtta durduğu için iki kez sayılamaz. Geri alınca toplamlar düzelir.
- Fiyatı bilinmeyen ürün “bedava” sayılmaz: *“3 ürün için toplam 2.400 TL
  planlandı. 2 ürünün fiyatı henüz belirtilmedi.”*
- Farklı para birimleri TL toplamına katılmaz, ayrıca sayılır.
- Bütçe aşımı yalnızca bilgilendirmedir; hiçbir işlem engellenmez. Banka
  veya kart bilgisi istenmez.

## Öncelik ve değer

Ağırlıklar: kombin potansiyeli 30, gerçek eksik 25, stil uyumu 15,
mevsim/hava 10, bütçe uyumu 10, kullanıcı önceliği 10. İlk dördü Stil
Kutusu sonucundaki bileşenlerin aynısıdır. Eksik veri ceza değildir (kalan
ağırlıklar yeniden ölçeklenir); fiyatı bilinmeyen ürün “bütçeye uygun”
sayılmaz. Benzer bir parça varsa puan ×0,6 olur ve parça adı gösterilir.

- **Yeni kombin başına maliyet** = hedef fiyat ÷ yeni kombin sayısı.
- **Giyim başına maliyet** = satın alma fiyatı ÷ bağlı kıyafetin gerçek
  giyilme sayısı (Commit #16). Sıfıra bölme yapılmaz; fiyat yoksa
  hesaplanmaz.

## Satın alma → gardırop

1. *Satın aldım*: fiyat (isteğe bağlı), tarih, mağaza, marka, beden, not,
   *Gardırobuma ekle*. Çift dokunma tek kayıt oluşturur (ekran + controller
   + depo düzeyinde idempotent).
2. *Gardırobuma ekle* açıksa mevcut `ClothingItemEditorScreen` şablondan
   doldurulmuş açılır. Kullanıcı kaydetmeden gardırop kaydı oluşmaz.
3. Kıyafet kimliği sabittir (`shop-<kayıt>`), tekrar denemeler ikinci
   kıyafet oluşturmaz. Kayıt `linkedClothingItemId` ile bağlanır, Stil
   Kutusu önerisi “Zaten sahibim” olarak işaretlenir, analiz yenilenir.
4. Kıyafet eklenemese bile satın alma korunur; listeden tekrar
   *Gardırobuma ekle* seçilebilir. Satın alma kaydını silmek kıyafeti
   silmez.

## Affiliate durumu

`AffiliateConfiguration.disabled` varsayılandır; hiçbir affiliate ID,
ortaklık kodu veya izleme parametresi yoktur. Gelecekte resmî bir anlaşma
olursa yalnızca `DirectRetailerLinkProvider` yapılandırması değişir, onay
penceresi açıklamayı gösterir. Komisyon, sıralamayı veya puanı etkilemez.

## Firestore modeli

| Yol | Alanlar |
|---|---|
| `users/{uid}/styleBoxWishlist/{itemId}` | `id, ownerId, templateId?, name, category, preferredColor, preferredSize, preferredBrand, preferredRetailerId, targetPriceMinor, actualPriceMinor, currencyCode, priority, status, notes, linkedClothingItemId, createdAt, updatedAt, purchasedAt` |
| `users/{uid}/shoppingPreferences/default` | tercih alanları, `ownerId, createdAt, updatedAt` |
| `users/{uid}/shoppingBudgets/{yyyy-MM}` | `ownerId, month, limitMinor, currencyCode, createdAt, updatedAt` |

Ayrı `shoppingPurchases` koleksiyonu **yoktur**: satın alma, liste
kaydının bir durumudur. Satın alma geçmişi sayfalı okunur
(`status == purchased`, `purchasedAt DESC, id DESC`; dizin
`firestore.indexes.json` içinde).

### Geçiş

Tembel ve idempotent: #17 kayıtları (`ownerId, templateId, createdAt,
updatedAt`) okunurken eksik alanlar şablondan ve varsayılanlardan
tamamlanır (durum *İstek listesinde*, öncelik *Normal*, TRY). İlk
düzenlemede tam biçimde yazılır. Toplu yeniden yazma yapılmaz; eski
biçim kurallarda geçerli kalır.

### Kurallar

- Yalnızca giriş yapmış sahip okur/yazar; `ownerId` belge yoluyla eşleşir,
  `createdAt` ve `templateId` değişmez.
- Bilinmeyen alan reddedilir (`hasOnly`).
- Şablon kaydında `templateId == belge kimliği`; elle eklenende kimlik
  `^manual-[a-z0-9]{6,40}$` ve ad zorunlu.
- Tutarlar tam sayı, 0…1.000.000.000 kuruş; para birimi TRY/USD/EUR;
  durum/öncelik/kategori listeden.
- `purchased` için `purchasedAt` zorunlu; diğer durumlarda satın alma
  tarihi ve fiyatı boş olmalı.
- `linkedClothingItemId` kullanıcının kendi `wardrobeItems` belgesi olmalı.
- Tercih belgesinin kimliği `default`; bütçe belge kimliği geçerli ay ve
  `month` alanıyla aynı.
- Önceki koleksiyonların kuralları gevşetilmedi.

Bütçe, beden ve alışveriş bilgileri loglanmaz. Hesap değiştiğinde
controller önceki kullanıcının verisini temizler.

## Manuel test listesi

1. Stil Kutusu → bir öneri → *Mağazalarda Ara* → arama metnini düzenle →
   Trendyol → onay penceresinde alan adını gör → *Siteye git*.
2. Mavi (ana sayfa modu) → *Metni kopyala* → siteye git.
3. Uçak modunda bir mağaza aç → hata penceresi → *Tekrar dene* / *Ana
   sayfayı aç* / *Aramayı kopyala*.
4. Yıldız ile favori mağaza seç → listede en üstte; Asistan'da kısayol.
5. Stil Kutusu menüsü (alışveriş çantası) → *Alışveriş Listem* → *Ürün
   ekle* → `1.250,50` hedef fiyat → listede ve bütçe cümlesinde görünür.
6. *Bütçem* → `2.000` → planlanan aşarsa kırmızı bilgilendirme görünür,
   hiçbir şey engellenmez.
7. Bir ürün → *Satın aldım* → fiyat gir → kıyafet düzenleyici açılır →
   kaydet → dolapta bir kez görünür; Stil Kutusu önerisi kaybolur;
   Asistan'da “Gardırobunda”.
8. Aynı akışta düzenleyiciden geri çık → satın alma kalır, “Henüz
   gardıroba eklenmedi”; menüden *Gardırobuma ekle*.
9. *Satın almayı geri al* → harcama düşer, kıyafet silinmez.
10. Ay sonu/başında harcamanın doğru aya düştüğünü kontrol et.
11. Demo moddan çıkıp hesapla giriş yap → önceki verinin görünmediğini
    kontrol et.
12. 320 pt genişlikte (küçük telefon) ekranlarda taşma olmadığını kontrol
    et.

## Bilinen sınırlamalar

- Canlı ürün, fiyat, stok, indirim, yorum veya fiyat karşılaştırması yoktur
  (resmî API/iş ortaklığı olmadan eklenmeyecek).
- Mağaza filtreleri (fiyat/renk/beden) kullanılmaz; doğrulanmadı.
- Mağazaların arama biçimleri zamanla değişebilir; katalog elle
  güncellenmelidir. Zara için yalnızca İngilizce TR vitrini doğrulandı.
- Bütçe yalnızca TRY toplar; diğer para birimleri ayrıca sayılır, kur
  dönüşümü yoktur.
- Stil Kutusu puanı yalnızca listede gösterilen (eşik üstü) öneriler için
  vardır; diğer şablon kayıtlarında öncelik bütçe ve kullanıcı önceliğiyle
  hesaplanır.
