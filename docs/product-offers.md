# "Bu parçayı bul" — mağaza ürünleri

Stil Kutusu'nda bir önerinin detayında (ör. **Siyah bot**), o parçanın mağazalardaki gerçek karşılıkları gösterilir:

- **En fazla 5 ürün**, her biri **farklı markadan**.
- Her kartta fotoğraf, marka, ürün adı, fiyat, mağaza adı ve fiyatın kontrol edildiği tarih var.
- **Karta dokunmak**, ürünün mağazadaki sayfasını cihazın tarayıcısında açar.

**Veri yoksa bölüm hiç görünmez**, ekran eskisi gibi kalır. Uygulama hiçbir ürünü, fiyatı veya bağlantıyı kendisi üretmez; yalnızca senin girdiğin kayıtları gösterir.

## Ürünler nerede tutulur?

Firestore'da üst düzeyde `productOffers` koleksiyonunda. Her belge bir ürün.

- **Okuma:** Yalnızca giriş yapmış kullanıcılar; tek sorguda en fazla 20 belge. Demo modunda bölüm görünmez.
- **Yazma:** Uygulamadan **kimse** yazamaz. Ürünleri Firebase Console'dan ya da ileride bir sunucu işiyle (Admin SDK) girersin.

Kurallar `firestore.rules` içinde, testleri `firestore-tests/firestore.rules.test.mjs` içinde. Sorgunun indeksi `firestore.indexes.json` içinde.

## Belge alanları

| Alan | Tür | Zorunlu | Açıklama |
|---|---|---|---|
| `templateId` | string | ✅ | Stil Kutusu önerisinin kimliği, ör. `shoe-black-boots`. Kimlikler `lib/features/style_box/data/clothing_template_catalog.dart` içinde. |
| `active` | bool | ✅ | `false` ise gösterilmez. |
| `rank` | number | ✅ | Sıra; küçük olan önce. |
| `retailerId` | string | ✅ | Uygulamanın mağaza listesindeki kimlik: `trendyol`, `hepsiburada`, `amazon-tr`, `lc-waikiki`, `defacto`, `koton`, `mavi`, `zara`, `hm`, `mango`. |
| `brand` | string | ✅ | Marka, en çok 40 karakter. Aynı markadan yalnızca biri gösterilir. |
| `title` | string | ✅ | Ürün adı, en çok 120 karakter. |
| `productUrl` | string | ✅ | Ürün sayfası. **HTTPS** olmalı ve **tam olarak o mağazanın resmi alan adında** olmalı (ör. `https://www.trendyol.com/...`). Değilse ürün gösterilmez. |
| `imageUrl` | string | | Ürün fotoğrafı (HTTPS). |
| `imageRightsConfirmed` | bool | | Fotoğrafı kullanma izni olduğunu onaylar. **`true` değilse fotoğraf gösterilmez**, yerine mağaza simgesi çıkar. |
| `priceMinor` | number | | Fiyat, kuruş cinsinden (1.299,90 TL → `129990`). |
| `currency` | string | | Şimdilik yalnızca `TRY`. |
| `priceCheckedAt` | timestamp | | Fiyatı kontrol ettiğin an. **7 günden eskiyse** fiyat yerine "Fiyat mağazada" yazar. |
| `isAffiliate` | bool | | Bağlantı komisyonluysa `true`. Ekran "komisyon alabiliriz" açıklamasını gösterir. |
| `isSponsored` | bool | | Mağaza bu listeleme için ödeme yaptıysa `true`. Kartta "Sponsorlu" etiketi çıkar. |

## Hukuki kontrol listesi (ürün eklemeden önce)

Bu liste hukuki danışmanlık yerine geçmez; ticari bir anlaşma yapmadan önce bir uzmana danış.

- [ ] **Fotoğraf izni:** Ürün fotoğrafları markanın veya mağazanın. Fotoğrafı yalnızca izin aldıysan kullan: yazılı izin, affiliate programının sağladığı görsel ya da markanın basın kiti. Ancak o zaman `imageRightsConfirmed: true` yap.
- [ ] **Doğru fiyat:** Fiyatı girerken `priceCheckedAt` alanını da güncelle. Uygulama eski fiyatı zaten gizliyor, ama yanlış fiyat girme.
- [ ] **Açıklık:** Komisyon alıyorsan `isAffiliate`, ödeme aldıysan `isSponsored` alanını mutlaka `true` yap. Reklam ve ticari ilişki gizlenmemeli.
- [ ] **Mağaza kuralları:** Ürün bilgilerini mağazanın sitesinden otomatik toplama (scraping) yapma; mağazanın izin verdiği yolları kullan: anlaşma, affiliate dosyası ya da API.
- [ ] **Gizlilik politikası:** `site/privacy.html` bu özelliği anlatıyor. Komisyonlu veya sponsorlu bağlantılar eklediğinde ilgili bölümü gözden geçir.

## Affiliate'e geçiş

Amazon Türkiye ya da bir affiliate ağı onaylanınca ürünleri elle girmek yerine bir sunucu işi aynı alanlarla `productOffers` belgelerini yazar ve fiyatları her gün yeniler. Uygulamada değişiklik gerekmez. API anahtarları yalnızca sunucuda durur, uygulamaya veya repoya girmez.
