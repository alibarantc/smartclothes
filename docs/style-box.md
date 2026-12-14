# Stil Kutusu — Eksik Parça Analizi ve Kombin Potansiyeli

Stil Kutusu kullanıcının **gerçek gardırobunu** cihaz üzerinde inceler.
Eksik parçaları bulur, her aday parçanın kaç yeni kombin kazandıracağını tam
olarak hesaplar ve sonucu açıklanabilir bir 0–100 öncelik puanıyla sıralar.

Alışveriş, marka, mağaza, fiyat, ödeme ve bildirim bu sürümün kapsamı
dışındadır. Ücretli bir yapay zekâ servisi de kullanılmaz.

## Modül mimarisi

```
lib/features/style_box/
  data/clothing_template_catalog.dart      43 yerel şablon
  models/
    clothing_template.dart                 ClothingTemplate, ColorFamily, GarmentKind
    wardrobe_gap.dart                      WardrobeGap (kalıcı), LaundryGap (geçici)
    wardrobe_analysis.dart                 özet + veri düzeyi
    outfit_potential.dart                  OutfitPotential, OutfitPreview
    style_box_recommendation.dart          puan, öncelik, gerekçe, güven
    style_box_preferences.dart             tercihler, istek listesi, geri bildirim
  services/
    wardrobe_similarity_service.dart       benzer parça tespiti
    outfit_potential_service.dart          WardrobeIndex + doğrudan sayım
    wardrobe_gap_analysis_service.dart     A–F eksikleri, çamaşır, az kullanılan
    style_box_scoring_service.dart         ağırlıklar ve tam akış (run)
  repositories/                            yerel / Firestore / fabrika
  controllers/style_box_controller.dart    paylaşılan durum, önbellek, isolate
  presentation/                            ekran, detay, istek listesi, ana sayfa
```

Yeniden kullanılan parçalar şunlar:

* `OutfitRecommendationService`: Motor iki fonksiyona ayrıldı. `buildAll`
  geçerli tüm kombinleri üretir, `selectTop` ise ilk 5'i seçer. Ayrıca
  `scoreOutfit`, `isNeutralColor` ve `isNeutralOrMatching` dışa açıldı.
  Günlük önerilerin davranışı değişmedi: yalnızca temiz parçalar kullanılıyor
  ve 5 sonuç sınırı korunuyor.
* `OutfitPersonalization`: Açık stil seçimleri ile referans görünümlerden
  ölçülen stil ve renkleri taşır.
* `WeatherController`, `SavedOutfitsController` ve `WearHistoryController`
  analiz girdilerini sağlar.

Stil Kutusu'na Ana Sayfa'daki "Stil Kutusu" bölümünden ve Kombinler
ekranının üst çubuğundaki simgeden ulaşılır. Alt navigasyona yeni sekme
eklenmedi.

## Kıyafet şablon kataloğu

Katalogda **43** şablon var:

| Kategori | Adet |
| :--- | ---: |
| Üst giyim | 10 |
| Alt giyim | 10 (2'si etek) |
| Dış giyim | 8 |
| Ayakkabı | 8 |
| Elbise | 3 |
| Aksesuar | 4 |

Her şablonda şu alanlar bulunur: `id`, `name`, `category`, `kind`,
`subtype`, `color`, `colorFamily`, `colorValue` (yalnızca renk göstergesi),
`styles`, `seasons`, `occasions`, `warmthLevel`, `isWaterproof`,
`isWindproof`, `isBreathable` ve `description`. Kategori, mevsim, kullanım
alanı, stil ve alt tür için uygulamanın kendi enum'ları kullanılır.

Kurallar:

* ID'ler kararlıdır ve istek listesi/geri bildirim belgelerinde saklanır.
* Şablonlar ürün değildir; marka, fiyat veya stok bilgisi içermez.
* Görsel olarak internet resmi kullanılmaz; renk üzerinde kategori ikonu
  gösterilir.
* Elbise ve etek şablonları yalnızca dolabında elbise veya etek olan ya da
  Stil Kutusu'nda "Elbise ve etek önerilerini göster" seçeneğini açan
  kullanıcıya önerilir. Uygulama cinsiyet tahmini yapmaz.

## Gerçek ve sanal kıyafet ayrımı

Aday parça yalnızca bellekte, `stylebox-candidate:<id>` kimlikli geçici bir
`ClothingItem` olarak var olur. Bu nesne şunların hiçbirine yazılmaz:
gardırop, Firestore `wardrobeItems`, kayıtlı kombinler, günlük öneriler ve
kullanım geçmişi.

`WardrobeIndex.build` bu önekle başlayan kimlikleri yok sayar. Ayrıca
`wardrobeItems` kuralları bu kimlik biçimini reddeder. Örnek kombinlerde aday
parça "Önerilen parça" olarak işaretlenir ve fotoğraf yerine renkli bir ikonla
gösterilir. Diğer parçalar kullanıcının kendi kıyafetleridir ve kendi
fotoğraflarıyla görünür.

"Kıyafet olarak ekle" mevcut kıyafet editörünü alanları doldurulmuş olarak
açar (`prefill`). Kayıt yalnızca kullanıcı "Kaydet"e basınca oluşur.
Kaydetmeden çıkılırsa hiçbir şey yazılmaz.

## Eksik parça algoritması

Analizde kullanıcının **temiz ve kirli tüm kıyafetleri** sahip olunan
parçalar sayılır. Kirli bir beyaz tişört "beyaz tişört eksik" sonucu doğurmaz.
Onun yerine geçici bir `LaundryGap` oluşturulur, örneğin:

> Beyaz tişört şu anda kirli. Temizlendiğinde 6 farklı kombin oluşturabilirsin.

Buradaki 6, şu an temiz olan parçalarla yapılan gerçek bir sayımdır.

Her eksiklik (`WardrobeGap`) bir kimlik, önem derecesi (`critical`,
`important` veya `minor`), Türkçe başlık, dolaptaki sayılara dayanan bir
kanıt cümlesi ve onu kapatacak şablonları taşır.

| Tür | Kural |
| :--- | :--- |
| A. Kategori | Üst, alt veya ayakkabı yok. Hiç kombin kurulamıyorsa kritiktir. Elbise giyen birinde üst/alt eksikliği küçük sayılır. Serin mevsimde ya da 12 °C altında dış giyim yoksa önemlidir. |
| B. Renk | Bir temel kategoride rengi tanınan en az 2 parça var ve hiçbiri nötr değil. Ayrıca beğenilen referans renklerinden hiçbiri dolapta yoksa küçük bir eksiklik sayılır. |
| C. Mevsim | Kategorideki parçaların **hepsi** o mevsimi açıkça dışlıyorsa eksiklik vardır. Mevsim bilgisi girilmemiş parça her mevsime uygun sayılır (motorla aynı). Geçiş mevsimi için dış giyim ayrıca değerlendirilir. |
| D. Kullanım alanı | Günlük kullanım her zaman değerlendirilir. İş için klasik, şık veya minimal stil; resmi/özel gün için şık veya klasik stil; spor için sportif stil tercih edilmiş olmalıdır. "Özel gün" mevcut `formal` değerine eşlenir. |
| E. Hava | Yağmur: su geçirmez dış giyim yok (yağışlı havada önemli). Soğuk: ısısı 4–5 olan bir parça veya mont yok (kışın ya da 10 °C altında). Sıcak: 25 °C ve üstünde nefes alan veya çok hafif üst yok. Rüzgâr: 30 km/sa ve üstünde rüzgâr geçirmez dış giyim yok. |
| F. Stil | Tercih edilen bir stil, stil etiketi olan en az 3 parçanın hiçbirinde yok. |

Kullanıcının tercih etmediği bir kategoride parçası olmaması eksiklik
sayılmaz. Bilinmeyen veri de eksiklik sayılmaz.

Hava verisi yoksa analiz yine çalışır; mevsim günün tarihinden hesaplanır.

Veri düzeyi üçe ayrılır:

* `empty`: dolap boş.
* `limited`: 8'den az parça var veya hiç kombin kurulamıyor.
* `sufficient`: diğer durumlar.

## Benzerlik algoritması

Bir parça önerilmeden önce aynı kategorideki her kıyafetle karşılaştırılır:

| Alan | Ağırlık | Puanlama |
| :--- | ---: | :--- |
| Kategori + alt tür (kind) | 40 | Aynı tür: 40. Tür bilinmiyorsa: 20 ve güven düşük. Farklı tür: 0. |
| Renk / renk ailesi | 25 | Aynı renk: 25. Aynı aile: 15. Renk tanınmıyorsa hesaba katılmaz. |
| Stil etiketleri | 15 | Ortak etiket oranı (Jaccard). Etiket yoksa hesaba katılmaz. |
| Mevsim | 10 | Şablonun mevsimlerinden karşılanan oran. Bilinmiyorsa hesaba katılmaz. |
| Kullanım alanı | 10 | Aynı yöntem. |

`benzerlik = kazanılan / bilinen ağırlık`

* Farklı kategori hiçbir zaman eşleşmez.
* İki türün de bilindiği ve farklı olduğu durumda (örneğin siyah tişört ile
  siyah kazak) benzerlik en fazla 0,5 olur.
* Bilinen ağırlık 65'in altındaysa veya tür bilinmiyorsa güven düşüktür.

Eşikler:

* ≥ 0,85 ve güvenli: öneri gösterilmez.
* ≥ 0,85 ama güven düşük, ya da 0,65–0,84 arası: puan × 0,6 ve gerekçede
  benzer parça adı geçer.
* < 0,65: öneri diğer kriterlere göre değerlendirilir.

## Kombin potansiyeli formülü

Geçerli temel kombinler motorla aynıdır: **üst + alt + ayakkabı** veya
**elbise + ayakkabı**. Motorun 5 sonuç sınırı burada uygulanmaz.

`WardrobeIndex` parçaları kategoriye göre bir kez gruplar; tüm parçalar ve
yalnızca temiz parçalar için ayrı gruplar tutar. Sayılar kombinler tek tek
üretilmeden, doğrudan hesaplanır:

| Aday | Yeni temel kombin |
| :--- | :--- |
| Üst | alt × ayakkabı |
| Alt | üst × ayakkabı |
| Ayakkabı | üst × alt + elbise |
| Elbise | ayakkabı |
| Dış giyim / aksesuar | 0 (ayrı metrik) |

* `newOutfits` tüm sahip olunan parçalarla uzun vadeli sayıdır.
  `newOutfitsToday` yalnızca şu an temiz olan parçalarla hesaplanır.
* `completableOutfits` dış giyim ve aksesuar içindir: mevcut temel
  kombinlerden, parçaları adayın mevsimleriyle uyumlu olan ve aday eklendiğinde
  en fazla bir vurgu rengi kalan (motorun renk uyumu kuralı) kombinlerin
  sayısıdır. Renk sınıflarına göre O(n) zamanda sayılır:
  * Vurgu renkli aday `a` için: `(T_N+T_a)(B_N+B_a)(S_N+S_a) + (D_N+D_a)(S_N+S_a)`
  * Nötr aday için: `W(∅) + Σ_a [W(a) − W(∅)]`
  * Burada `W(a)`, renkleri {nötr, a} içinde kalan kombin sayısıdır.
* Yinelenen kimlikler ve başka kullanıcının parçaları sayılmaz. Mevcut
  kombinler yeni sayılmaz; tanım gereği yeni kombinler adayı içerir.
* İki ayrı metrik vardır: "N yeni kombin oluşturabilirsin" ve "N mevcut
  kombinini tamamlayabilir".
* Örnek kombinler için her karşı kategoride adayla en iyi puanı alan 6 parça
  seçilir. Bunların çaprazları motorun `scoreOutfit` puanıyla sıralanır ve en
  iyi 3 tanesi tutulur. Kombin kimliği, sıralanmış parça kimliklerinin `|` ile
  birleştirilmesidir.
* Doğruluk: 40 rastgele gardırop × 43 şablon için optimize sayım, tüm
  kombinleri tek tek sayan brute-force referansla birebir aynı sonucu verdi
  (`outfit_potential_service_test.dart`).

## Puanlama ağırlıkları

Sabitler `StyleBoxWeights` içinde tutulur. Her bileşen 0..1 arasında bir
değer üretir:

| Bileşen | Ağırlık | Değer |
| :--- | ---: | :--- |
| Yeni kombin potansiyeli | 30 | `min(1, yeni/8)`; dış giyim ve aksesuar için `min(1, tamamlanan/10)` |
| Stil profili uyumu | 20 | Açık seçimle eşleşme 1, yalnız ölçülen profille 0,7, eşleşme yok 0. **Stil sinyali yoksa hesaba katılmaz.** |
| Gerçek kategori eksikliği | 15 | En güçlü ilgili eksiklik: kritik 1, önemli 0,7, küçük 0,4, yok 0 |
| Renk uyumu | 10 | Birlikte giyileceği parçalardan uyumlu olanların oranı; beğenilen renkse yukarı çekilir. Renk bilinmiyorsa hesaba katılmaz. |
| Mevsim ve hava | 10 | Mevsime uygunsa 0,7. Yağmur + su geçirmez, soğuk + sıcak tutan ya da sıcak + hafif ise +0,3. Tersi −0,4. Hava verisi yoksa mevsime göre 1 / 0,3. |
| Kullanım alışkanlıkları | 10 | Sık giyilen (ortanca ve üstü) karşı parçalardan uyumlu olanların oranı. **Kullanım geçmişi yoksa hesaba katılmaz.** |
| Favori / kayıtlı kombinler | 5 | Uyumlu kayıtlı kombin sayısı + favoriler: `min(1, x/4)`. **Kayıtlı kombin yoksa hesaba katılmaz.** |

```
puan = round(100 × Σ ağırlık·değer / Σ ağırlık(mevcut bileşenler))
```

Eksik sinyaller ceza sayılmaz; kalan ağırlıklar yeniden normalize edilir.

* Benzer parça varsa puan × 0,6 olur. Çok benzer ve güvenli eşleşme varsa
  öneri elenir.
* Güven seviyesi:
  * Düşük: veri düzeyi yeterli değilse veya yalnızca bir bileşen sıfırdan
    büyükse. Bu durumda puan en fazla 59 olur, çünkü yetersiz veriye kesin
    puan verilmez. Kritik bir eksiklik varsa öneri en az 40 puanla görünür
    kalır.
  * Yüksek: mevcut ağırlık ≥ 80 ve en az 3 pozitif sinyal varsa.
  * Diğer durumlarda orta.
* Sıralama: puan, sonra yeni kombin sayısı, sonra şablon kimliği.
  Eşitliklerde sonuç her zaman aynıdır.
* Gösterim: 40 ve üzeri gösterilir. Üst listede en fazla 10 öneri, kategori
  başına en fazla 3 öneri ve aynı tür + renk ailesinden yalnızca 1 öneri
  bulunur.
* Öncelik bantları: 80–100 Yüksek öncelik, 60–79 Faydalı olabilir, 40–59
  Alternatif öneri, 0–39 gösterilmez. Puan satın alma zorunluluğu anlamına
  gelmez; detay ekranında bu açıkça yazar.

Gerekçeler yalnızca gerçekten hesaplanan sinyallerden üretilir. Örnekler:
"… ile 8 yeni kombin oluşturabilirsin.", "Klasik stil tercihlerinle
eşleşiyor.", "Yağmurlu günlerde kullanabileceğin bir alternatif.", "Favori
kombinlerinden 1 tanesini tamamlayabilir.", "Gardırobunda benzer bir parça
bulunmuyor." ve eksikliğin kanıt cümlesi. Veri sınırlıysa bu da belirtilir.

## İstek listesi ve tercihler

* İstek listesine ekleme ve çıkarma vardır. Aynı şablon ikinci kez
  eklenemez; belge kimliği şablon kimliğidir ve ekleme işlemi idempotenttir.
* "Bunu istemiyorum" öneriyi gizler. Gizlenen öneri "Gizlenen öneriler"
  bölümünden geri getirilebilir.
* "Zaten sahibim" ile dolaptaki bir parça eşleştirilebilir, yeni kıyafet
  eklenebilir ya da öneri eşleştirmeden işaretlenebilir. Otomatik olarak
  kıyafet oluşturulmaz.
* "Kıyafet olarak ekle" editörü alanları doldurulmuş olarak açar. Kayıt
  başarılı olursa şunlar olur: kıyafet analize eklenir, öneri
  `alreadyOwned` olarak bağlanır (`linkedClothingItemId`), istek listesinden
  çıkar ve analiz yeniden çalışır. İptal edilirse veya kayıt başarısız olursa
  hiçbir veri değişmez.
* Elbise/etek ayarı cihazda, hesap başına saklanır
  (`smartclothes.styleBoxSettings.v1.<owner>`).

## Firestore veri yapısı

```
users/{uid}/styleBoxWishlist/{templateId}
  { ownerId, templateId, createdAt, updatedAt }
users/{uid}/styleBoxFeedback/{templateId}
  { ownerId, templateId, feedbackType: notInterested|alreadyOwned,
    linkedClothingItemId?, createdAt, updatedAt }
```

Analiz sonuçları Firestore'a yazılmaz; analizin tamamı cihazda yapılır.

Demo modunda veriler SharedPreferences'ta
`smartclothes.styleBox.v1.<owner>` anahtarıyla tutulur. Geri bildirim yazmak
ile istek listesinden çıkarmak tek işlemde yapılır (Firestore'da transaction).

## Güvenlik kuralları

* Okuma ve yazma yalnızca oturum açmış sahibine açıktır (`isOwner`).
* `hasAll` + `hasOnly` ile alan listesi sabittir. `ownerId == uid` ve
  `templateId == belge kimliği` olmalıdır; şablon kimliği `^[a-z0-9-]{1,64}$`
  biçimindedir.
* `feedbackType` yalnızca `notInterested` veya `alreadyOwned` olabilir.
* `linkedClothingItemId` yalnızca `alreadyOwned` ile kullanılabilir ve
  kullanıcının kendi `wardrobeItems` koleksiyonunda var olmalıdır
  (`exists`). Eksik veya başka kullanıcıya ait kıyafet reddedilir.
* Güncellemede `ownerId`, `templateId` ve `createdAt` değişemez;
  `updatedAt ≥ createdAt` olmalıdır.
* Önceki koleksiyonlarda gevşetme yapılmadı. Tek değişiklik bir
  sıkılaştırmadır: `wardrobeItems` belge kimliği artık uygulamanın zaten
  kullandığı `^[a-zA-Z0-9_-]{1,128}$` biçiminde olmalıdır. Bu sayede
  `stylebox-candidate:` önekli sanal kimlikler gardıroba yazılamaz.
* Stil Kutusu için yeni bir önbellek koleksiyonu yoktur ve catch-all kuralı
  yine her şeyi reddeder.

Ek indeks gerekmez; koleksiyonlar sorgu filtresi olmadan okunur.

## Önbellek ve eşzamanlılık

`StyleBoxController` her hesap için girdileri bir kez okur: kıyafetler,
istek listesi/geri bildirim, stil profili ve ayar. Kıyafetler, varsa
`WearHistoryController`'ın güncel listesinden alınır.

Analiz şu durumlarda yeniden çalışır:

* Kıyafet ekleme, silme veya düzenleme (Dolabım → `WearHistoryController.updateWardrobe`)
* Temiz/kirli değişikliği (Bugün Giydim, geri alma, düzenleme)
* Kullanım geçmişi değişikliği
* Kayıtlı veya favori kombin değişikliği (`SavedOutfitsController`)
* Hava değişikliği (`WeatherController`)
* Öneri gizleme, geri getirme, sahiplik ve istek listesi işlemleri
* Elbise/etek ayarı
* Stil profili değişikliği (ekran her açıldığında `refresh`)
* Kullanıcı değişikliği

Diğer kurallar:

* Gelen bildirimler önceki değerle karşılaştırılır; ilgisiz bildirimler analizi
  tetiklemez.
* İstekler `debounce` (120 ms) ile tek çalıştırmada birleşir.
* Her çalıştırma bir sürüm numarası taşır. Daha yeni bir girdi veya başka bir
  hesap geldiyse eski sonuç atılır.
* 250 parçadan büyük gardıroplar `Isolate.run` ile arka planda analiz edilir.
* Ana Sayfa analiz bitmesini beklemez; o sırada "Dolabın analiz ediliyor…"
  yazısı görünür.

## Performans ölçümleri

`test/features/style_box/style_box_performance_test.dart` ile sentetik
gardıroplarda tam akış ölçüldü (index, analiz, 43 aday, puanlama ve örnek
kombinler). Her boyut önce bir kez ısındırıldı, ardından 5 çalıştırmanın
ortancası alındı.

Ortam: `flutter test` (Dart VM, JIT/debug), 2 çekirdekli bulut konteyneri.
Bu, cihazdaki release derlemesinden yavaş bir ortamdır.

| Parça | Temel kombin sayısı | Ortanca süre |
| ---: | ---: | ---: |
| 50 | 784 | 24 ms |
| 100 | 6 076 | 25 ms |
| 250 | 94 572 | 46 ms |
| 500 | 741 169 | 87 ms |

Kombin sayısı katlanarak artarken süre neredeyse doğrusal artar, çünkü
kombinler tek tek üretilmez. Bu değerler fiziksel bir telefonda ölçülmedi;
cihaz ölçümü manuel test listesinde yer alıyor.

## Testler

* Birim testleri: katalog, benzerlik, eksik analizi (kirli parçanın sahip
  olunan sayılması, geçici/kalıcı ayrımı, eksik metadata), potansiyel
  (brute-force karşılaştırması dahil), puanlama (0–100, deterministik
  sıralama, çeşitlilik, boş/az/tam gardırop, geçmiş ve hava olmadan çalışma).
* Depo sözleşmesi: yerel ve fake Firestore. Kontrolcü: isolate yolu, istek
  birleştirme, hesap değişimi.
* Widget testleri: ekran, kartlar, filtre, sıralama, istek listesi, detay,
  "Zaten sahibim", editör yönlendirmesi ve kaydetme, ana sayfa,
  boş/kirli/hata/yükleniyor durumları, 320 pt genişlik.
* Emulator testleri (`firestore-tests/`): yetkisiz erişim, başka kullanıcı,
  geçersiz alanlar, sahiplik, geçerli kayıt, güncelleme/silme ve önceki
  kuralların korunması.

## Cihazda manuel test listesi

1. Boş hesapla Stil Kutusu'nu aç → "Önce dolabını tanıyalım" ve "Kıyafet
   ekle" görünmeli; alışveriş listesi görünmemeli.
2. Ayakkabısız bir dolap → ayakkabı önerileri "Yüksek öncelik"te olmamalı
   (sınırlı veri) ama en üstte görünmeli.
3. Beyaz tişörtü kirli işaretle → "Gardırobunu daha iyi kullan"da çamaşır
   uyarısı çıkmalı; beyaz tişört önerisi gelmemeli.
4. Bir öneriyi istek listesine ekle → ikinci kez eklenmemeli; "Tümünü Gör"de
   görünmeli.
5. "Bunu istemiyorum" → öneri kaybolmalı; "Gizlenen öneriler"den geri
   gelmeli.
6. "Zaten sahibim" → dolaptan bir parça seç; öneri kaybolmalı.
7. "Kıyafet olarak ekle" → editör dolu açılmalı; kaydet → öneri kaybolmalı,
   özet sayısı artmalı. Vazgeç → hiçbir şey değişmemeli.
8. Örnek kombinlerde kendi fotoğrafların ve "Önerilen parça" etiketi
   görünmeli.
9. Yağmurlu havada yağmurluk önerisinin gerekçesi görünmeli.
10. Hesap değiştir → önceki hesabın istek listesi görünmemeli.
11. 300+ parçalık dolapta ekran donmamalı (isolate).
12. Telefonda (release derleme) analiz süresini ölç.

## Bilinen sınırlamalar

* Renk ailesi Türkçe renk sözcüklerinden çıkarılır. Tanınmayan renkler
  (ör. "desenli") karşılaştırmaya katılmaz.
* Parça türü alt türden veya addan çıkarılır (ör. "kazak", "jean"). Bilinmeyen
  türde güven düşüktür.
* Elbise/etek ayarı cihaza özeldir; hesaplar arasında eşitlenmez.
* Stil profili değişikliği otomatik bildirilmez; Stil Kutusu açıldığında
  yenilenir.
* Gerçek alışveriş ve marka yönlendirmeleri, fiyat, bildirim ve yapay zekâ
  önerileri sonraki aşamalarda ele alınacak.
* Kullanım geçmişinde çevrimdışı kayıt kuyruğu ve bağımsız manuel kayıt
  girişi sonraki geliştirmelerdir (bkz. `docs/wear-history.md`).
