# Kullanım Takibi, Kullanım Geçmişi ve Gardırop İstatistikleri

Bu belge Commit #16 ile gelen "Bugün Giydim" akışını, kullanım geçmişinin
nasıl saklandığını, istatistiklerin nasıl hesaplandığını ve öneri motorunun
geçmişi nasıl kullandığını anlatır.

## Kullanıcı akışı

"Bugün Giydim" şu yerlerde bulunur:

| Yer | Kaynak (`source`) |
| :--- | :--- |
| Öneri kartları (Kombinler → Öneriler) | `recommended` |
| Kayıtlı kombin detayı, Kaydedilenler, Favoriler, Ana Sayfa'daki kayıtlı kombin kartları | `saved` |
| Kıyafet detayı → "Kullanım Bilgileri" (tek parça) | `singleItem` |

`manual` değeri ileride kaydedilmemiş, elle seçilmiş kombinler için ayrılmıştır.

1. Parçalar mevcut dolapla karşılaştırılır. Dolapta olmayan veya sahipliği
   doğrulanamayan parça varsa kayıt açılmaz ve nedeni yazılır.
2. Onay sayfası açılır: kombin adı, fotoğraflar, parçalar, tarih, isteğe bağlı
   not (≤ 500 karakter) ve parça parça "kirli sepetine at" seçimi.
   Üst giyim, alt giyim ve elbiseler varsayılan olarak seçilidir; ayakkabı,
   dış giyim ve aksesuarlar seçili değildir.
3. Bugün için kirli parça varsa kaydetme düğmesi kapalıdır ve uyarı gösterilir.
   Tarih "Değiştir" ile geçmiş bir güne alınabilir; gelecek tarih seçilemez.
4. "Giyildi Olarak Kaydet" → tek işlemle kayıt + seçilen parçaların kirliye
   alınması + sayaçlar. Başarılı olunca "Geri Al" düğmeli SnackBar gösterilir.
   Hata olursa sayfa açık kalır, mesaj gösterilir ve tekrar denenebilir.

Çift dokunma: kaydetme sürerken düğme devre dışıdır; aynı parçalar + aynı gün
için ikinci bir istek, süren isteği paylaşır (`WearHistoryController`).
Yeniden deneme aynı kayıt kimliğini kullanır, bu yüzden ikinci kez yazılmaz.

## Modeller

`lib/features/wear_history/models/wear_history_entry.dart`

**WearHistoryEntry** (değişmez):

| Alan | Açıklama |
| :--- | :--- |
| `id`, `ownerId` | Kayıt ve sahibi |
| `outfitId?` | Kayıtlı kombinden geldiyse kombin kimliği |
| `outfitName` | 1–60 karakter |
| `clothingItemIds` | Anlık görüntülerden türetilir (1–8, tekrarsız) |
| `garmentSnapshots` | Parçanın o anki adı, kategorisi, rengi ve fotoğraf referansı |
| `wornAt` | UTC an |
| `localDate` | Kaydın yapıldığı yerel gün (`yyyy-MM-dd`), hiç değişmez |
| `timeZoneOffsetMinutes` | Kayıt anındaki saat dilimi farkı (±840) |
| `source` | `recommended`, `saved`, `manual`, `singleItem` |
| `dirtyItemIds` | Bu kayıtla kirliye alınan parçalar (⊆ `clothingItemIds`) |
| `notes?` | ≤ 500 karakter |
| `createdAt`, `updatedAt` | Oluşturma / son not düzenleme |

**GarmentSnapshot**: `clothingItemId`, `name`, `category`, `color`,
`photoReference?`. Fotoğraf yeniden yüklenmez ve base64 saklanmaz; yalnızca
parçanın depolama yolu kopyalanır. `://` veya `?` içeren (erişim anahtarı
taşıyabilecek) değerler okunurken atılır. Parça veya fotoğrafı silinmişse
geçmişte yer tutucu gösterilir, kayıt kaybolmaz.

`ClothingItem` dört alan kazandı: `wearCount`, `lastWornAt`,
`lastWearEntryId`, `laundryMutationId`. Eski kayıtlarda bu alanlar yoktur ve
`0`/boş olarak okunur. Kıyafet düzenleme ekranı sayaçları korur; çamaşır
durumunu elle değiştirmek `laundryMutationId` alanını temizler.

### Saat dilimi ve gece yarısı

* `localDate` kaydı yapan cihazın yerel gününden hesaplanır ve saklanır;
  başka bir saat diliminde okunduğunda yeniden hesaplanmaz.
* 23:59'da yapılan kayıt o güne, 00:01'de yapılan kayıt ertesi güne yazılır.
* Geçmiş güne yapılan kayıt o günün yerel 12:00'sine yazılır ve çamaşır
  durumunu değiştirmez (`dirtyItemIds` boş, kirli parça kontrolü yapılmaz).
* Gelecek tarih uygulamada ve kurallarda reddedilir (5 dk saat kayması payı).

## Firestore yapısı

```
users/{uid}/wearHistory/{entryId}             WearHistoryEntry + fingerprint
users/{uid}/wearKeys/w-{localDate}-{fingerprint}   { entryId }
users/{uid}/wardrobeItems/{itemId}            + wearCount, lastWornAt,
                                                lastWearEntryId, laundryMutationId
```

`fingerprint`, parça kimliklerinin sıralanıp `.` ile birleştirilmiş halidir
(kayıtlı kombinlerle aynı kural). `wearKeys` belgesi "aynı parçalar, aynı yerel
gün" kaydını sunucu tarafında tekil yapar; parça sırası fark etmez. Aynı gün
farklı kombinler ve farklı günlerde aynı kombin serbesttir.

Demo modunda aynı veri `SharedPreferences` içinde
`smartclothes.wearHistory.v1.<sahip>` anahtarında tutulur
(`LocalWearHistoryRepository`). Hesaplar birbirini görmez.

### Depolar

* `WearHistoryRepository` — arayüz: `recordWear`, `getWearEntry`,
  `listWearHistory` (sayfalı), `getWearHistoryByDate`, `getWearHistoryByGarment`,
  `getWearHistoryByOutfit`, `updateWearNotes`, `deleteWearEntry`, `undoWear`,
  `countWearEntries`.
* `FirestoreWearHistoryRepository`, `LocalWearHistoryRepository`
* `WearHistoryRepositoryFactory` — demo → yerel, oturum açık → Firestore.
* `WearTrackingService` — taslaktan kayıt üretir, varsayılan çamaşır seçimi,
  ön kontroller.
* `WearHistoryController` — ekranlar arası paylaşılan durum.

## İşlem (transaction) mimarisi

**Kayıt** tek transaction'dır:

1. Kayıt belgesini oku → varsa aynı isteğin tekrarıdır, saklanan kayıt döner.
2. Gün anahtarını oku → varsa `DuplicateWearException`.
3. Her parçayı oku → yoksa *missing*, bugün için kirliyse *dirty* ile durur
   (hiçbir şey yazılmaz).
4. Yaz: kayıt + gün anahtarı + her parçada `wearCount + 1`, `lastWornAt`,
   `lastWearEntryId`; seçilen parçalarda `laundryStatus = dirty`,
   `laundryMutationId = entryId`.

Firestore'da tüm okumalar yazmalardan önce yapılır; çakışmada SDK işlemi
yeniden dener. Yerel depoda yazmalar sahip başına sıraya alınır; dolap yazımı
başarısız olursa geçmiş yazımı geri alınır.

**Çevrimdışı:** Firestore transaction'ları çevrimdışı çalışmaz. Hata
`İnternet bağlantısı yok; kayıt yapılmadı.` olarak gösterilir, başarı
gösterilmez. Kuyruk kullanılmaz; yeniden deneme aynı kayıt kimliğiyle yapılır
ve idempotenttir.

## Geri alma ve silme

* **Geri Al** (`undoWear`): kayıt ve gün anahtarı silinir, sayaçlar −1 olur,
  `lastWornAt` kalan en yeni kayda döner. Bir parça yalnızca hâlâ bu kayıt
  yüzünden kirliyse (`laundryStatus == dirty` ve
  `laundryMutationId == entryId`) temize döner. Arada yıkanıp tekrar kirliye
  alınmış parça olduğu gibi kalır. İkinci kez çağırmak hiçbir şey değiştirmez.
* **Son giyilme tarihi:** Kaldırılan kayıt bir parçanın en yeni kaydıysa,
  o parçanın kalan en yeni kaydı parça başına ayrı bir sorguyla bulunur
  (`clothingItemIds array-contains`, en yeni 2 kayıt). Sonuç kombindeki
  diğer parçaların ne kadar sık giyildiğine bağlı değildir; tüm geçmiş
  taranmaz. Transaction, sorgudan sonra parçanın `wearCount` değerinin
  değişmediğini ve bulunan kaydın hâlâ var olduğunu doğrular; eşzamanlı bir
  kayıt/silme olduysa işlem güncel verilerle baştan yapılır (en fazla 5 kez).
* **Sil** (`deleteWearEntry`): onay ister; kayıt ve anahtarı silinir, sayaçlar
  güncellenir, çamaşır durumu değişmez. Kıyafetler ve kombinler asla silinmez.

## İstatistikler

`WardrobeUsageStatisticsService.compute` saf bir fonksiyondur. Girdi:

* dolabın güncel parçaları (sayaçlarıyla),
* sınırlı bir pencere: son 30 gün + içinde bulunulan ay
  (`windowStart`), tek bir tarih aralığı sorgusuyla okunur,
* toplam kayıt sayısı (`count()` toplama sorgusu; belgeler indirilmez).

Hesaplananlar: parça başına toplam giyilme, son giyilme tarihi, kaç gün
önce, son 7/30 gün; dolap için toplam kayıt, bu ay giyilen kombin sayısı (tek
parça kayıtları hariç), en çok / en az giyilen 5 parça, hiç giyilmeyenler,
son 30 günde giyilmeyenler, kategori dağılımı ve

```
kullanım oranı = son 30 günde en az bir kez giyilmiş mevcut parça sayısı
                 / mevcut parça sayısı × 100     (boş dolapta 0)
```

Silinmiş parçalar oranda sayılmaz; geçmişleri silinmez. Sayaçlar kayıtla aynı
transaction'da güncellendiği için silme, geri alma ve eşzamanlı işlemlerde
tutarlı kalır. Ekranlar geçmişin tamamını okumaz.

Ekranlar: Ana Sayfa'da kompakt özet (bugünkü kombin veya "Bugün ne giydin?",
bu ay, kullanım oranı, son giyilen, "Kullanım Geçmişine Git"); kıyafet
detayında "Kullanım Bilgileri" ("Bu parçayı henüz giymedin." dahil);
"Kullanım Geçmişi" ekranında liste (Bugün / Dün / tarih grupları, sayfalama),
aylık takvim (Türkçe ay/gün adları, işaretler, bugün vurgusu), filtreler ve
kayıt detayı (not düzenleme, silme, parça detayına geçiş, silinmiş parça
bilgisi).

## Öneri motoru puanlaması

`lib/features/outfits/services/usage_scoring_service.dart`,
sabitler `UsageScoreWeights` içinde:

| Sinyal | Puan |
| :--- | ---: |
| Aynı kombin bugün giyildi | −20 |
| Dün giyildi | −12 |
| Son 3 gün içinde | −6 |
| Son 7 günde ≥ 3 kez giyilen parça (parça başına) | −2, toplam en fazla −6 |
| 30+ gündür giyilmeyen parça | +3 |
| Hiç giyilmemiş parça | +4 |
| Parça bonusları toplamı | en fazla +8 |

Aynı kombin cezası birikmez; yalnızca en yakın adım uygulanır. Puanlama ilk
5'in seçilmesinden önce yapılır, hiçbir parçayı elemez; temiz parça, sahiplik,
hava, stil ve filtre kuralları aynen geçerlidir. Kullanıcının hiç kaydı yoksa
bağlam verilmez ve sonuçlar #15 ile birebir aynıdır. Gerekçeler yalnızca
gerçek veriden gelir: "Uzun süredir giymediğin parçalar", "Gardırobundan yeni
bir alternatif", "Son günlerde daha az kullandığın parçalar".

## Güvenlik kuralları

`firestore.rules`:

* `wearHistory`: yalnızca sahibi okur/yazar; alanlar `hasAll` + `hasOnly`;
  `id`/`ownerId` yol ile eşleşir; ad 1–60; 1–8 tekrarsız parça; parmak izi
  sıralı kimliklerle aynı; anlık görüntü sayısı = parça sayısı; `wornAt`
  gelecekte olamaz; `localDate` biçimi; saat dilimi ±840; `source` listesi;
  `singleItem` ⇔ tek parça; `dirtyItemIds` tekrarsız ve kaydın parçalarının
  alt kümesi; not ≤ 500.
  * create: her parça kullanıcının dolabında var (≤ 8 `exists`) ve aynı
    yazımda gün anahtarı bu kayda işaret ediyor (`getAfter`).
  * update: yalnızca `notes` ve `updatedAt` değişebilir.
  * delete: gün anahtarı da aynı yazımda silinmelidir.
* `wearKeys`: yalnızca `{ entryId }`; kimlik kaydın `localDate` + parmak
  izinden üretilmiş olmalı; güncellenemez; yalnızca kaydıyla birlikte silinir.
* `wardrobeItems`: yeni alanlar tip kontrollüdür; yeni parça `wearCount = 0`
  ile başlar; `wearCount` ya aynı kalır, ya +1 olur ve `lastWearEntryId`
  kaydı yazımdan sonra vardır, ya −1 olur ve kayıt yazımdan sonra yoktur.
  Böylece sayaç geçmişten bağımsız oynatılamaz.

Erişim bütçesi: 8 parçalık kayıt = 8 (`exists`) + 1 (`getAfter` anahtar) +
parça başına 1 `existsAfter` — 20 sınırının altında kalır (emulator testi
"an 8-piece record fits the rules access budget").

Mevcut `wardrobeItems`, `savedOutfits` ve `savedOutfitKeys` kuralları
gevşetilmedi.

## İndeksler

`firestore.indexes.json`:

* `wearHistory (wornAt DESC, id DESC)` — sayfalı liste
* `wearHistory (clothingItemIds CONTAINS, wornAt DESC, id DESC)` — parça
  geçmişi (sayfalı filtre), son kayıtlar ve geri almada "son giyilme" araması
* `wearHistory (outfitId ASC, wornAt DESC, id DESC)` — kombin geçmişi
  (sayfalı filtre)

`localDate` aralık sorgusu tek alanlıdır, otomatik indeks yeterlidir.
Canlıya almak için: `firebase deploy --only firestore:rules,firestore:indexes`.

## Testler

* Dart: `test/features/wear_history/` (model, depo sözleşmesi yerel +
  fake Firestore, kontrolcü, istatistik, widget) ve
  `test/features/outfits/usage_scoring_service_test.dart`.
* Emulator: `firestore-tests/firestore.rules.test.mjs` içindeki
  "wear history" grupları — yetkisiz erişim, başka kullanıcı, geçersiz veri,
  atomik yazım, eşzamanlı aynı kayıt (tek kazanan), hata halinde geri alma,
  sayaç bütünlüğü, eşzamanlı çamaşır değişikliğiyle geri alma.
  `cd firestore-tests && npm ci && npm test`.

fake_cloud_firestore gerçek transaction yalıtımı sağlamaz; eşzamanlılık ve
kurallar yalnızca emulator testleriyle doğrulanır.

## Cihazda manuel test listesi

1. Öneriler'de bir kartta "Bugün Giydim" → üst/alt seçili, ayakkabı seçili
   değil → kaydet → SnackBar; kirliye alınan parçalar önerilerden çıkar.
2. "Geri Al" → parçalar temize döner, Ana Sayfa özeti sıfırlanır.
3. Aynı kombini tekrar kaydetmeyi dene → "zaten kaydedilmiş" uyarısı.
4. Kirli parçalı kayıtlı kombin → bugün kapalı; tarihi dünlüğe çevirip kaydet
   → çamaşır durumu değişmez.
5. Kıyafet detayı → "Kullanım Bilgileri" → tek parça "Bugün Giydim".
6. Kullanım Geçmişi → Liste / Takvim, önceki ay, filtreler, kayıt detayında
   not düzenle ve sil.
7. İki cihazda aynı anda aynı kombini kaydet → yalnızca biri kaydedilir.
8. Uçak modunda kaydet → "İnternet bağlantısı yok; kayıt yapılmadı."
9. Hesap değiştir → önceki hesabın geçmişi görünmez.
10. 320 pt genişlikte onay sayfası ve takvim taşma yapmaz.

## Bilinen sınırlamalar

* Çevrimdışı kayıt kuyruğu yoktur; bağlantı gelince kullanıcı tekrar dener.
  (Sonraki geliştirme: idempotent bir çevrimdışı kuyruk — kayıt kimliği
  zaten sabit olduğu için tekrar gönderim güvenlidir.)
* Geçmişte değiştirilen parça adı/fotoğrafı eski kayıtlarda anlık görüntü
  olarak kalır (bilinçli tercih).
* `manual` kaynağı için ayrı bir giriş noktası henüz yok. (Sonraki
  geliştirme: kayıtlı olmayan, elle seçilmiş parçalarla bağımsız geçmiş
  kaydı.)
* Kombin ve parça filtreleri imleç (cursor) tabanlı sayfalanır; üst sınır
  yoktur. Tarih aralığı filtreleri aralığın tamamını tek seferde okur.
* Takvim ay başına bir sorgu yapar ve oturum boyunca önbellekte tutar.
