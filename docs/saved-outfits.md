# Commit #15 — Kaydedilen kombinler, favoriler ve manuel kombin

Kullanıcılar önerilen kombinleri kaydedebilir, favorilere ekleyebilir ve kendi gardıroplarındaki parçalardan manuel kombin oluşturabilir. Otomatik öneriler (Commit #12–#14) aynen korunur.

## 1. Veri modeli

`lib/features/saved_outfits/models/saved_outfit.dart`

| Alan | Tip | Kural |
| --- | --- | --- |
| `id` | `String` | `[a-zA-Z0-9_-]{1,128}` |
| `ownerId` | `String` | Oturumdaki kullanıcı (`uid` veya `demo`) |
| `name` | `String` | Kırpılır; boş olamaz; en fazla **60** karakter |
| `clothingItemIds` | `List<String>` | **2–8** parça; tekrar eden ID'ler ilk sıra korunarak atılır; kullanıcının sıralaması korunur |
| `fingerprint` | `String` (türetilmiş) | Sıralanmış ID'ler `.` ile birleştirilir; sıradan bağımsız kimlik |
| `isFavorite` | `bool` | |
| `source` | `manual` / `recommended` | Oluşturulduktan sonra değişmez |
| `notes` | `String?` | Kırpılır; boşsa `null`; en fazla **500** karakter |
| `occasion`, `season` | enum? | Önerinin filtreleri kayda geçer |
| `revision` | `int` | Her kayıtlı değişiklikte 1 artar; eski kayıtlarda yoksa 0 sayılır |
| `createdAt`, `updatedAt` | UTC | `updatedAt ≥ createdAt` |

- Model değişmezdir (`@immutable`) ve `copyWith` destekler. `notes`, `occasion` ve `season` için `clear…` bayrakları vardır.
- Kıyafetler yalnızca ID ile referans verilir. Fotoğraf veya kıyafet verisi kopyalanmaz; kıyafetin adı, fotoğrafı veya temizlik durumu değişince kombinde yeni hali görünür.
- `SavedOutfit.fromJson` bozuk kayıtlar için `FormatException` fırlatır; depolar bu kaydı atlar, listenin geri kalanı açılır. Bilinmeyen enum değerleri güvenli varsayılana düşer.
- Önerilen kombinler (`SuggestedOutfit`) geçici motor sonuçlarıdır ve ayrı modeldir.

Maksimum 8 parça: Firestore kuralları her parçanın sahipliğini bir `exists()` çağrısıyla doğrular; doküman başına erişim sınırı 10 olduğundan 8 parça + 1 anahtar kontrolü güvenli sınır içinde kalır. Bu sınır ÜST + ALT + AYAKKABI + DIŞ GİYİM + 4 aksesuar için yeterlidir.

## 2. Firestore koleksiyon yapısı

```
users/{uid}/savedOutfits/{outfitId}            kombin
users/{uid}/savedOutfitKeys/fp-{fingerprint}   { outfitId }   ← tekillik anahtarı
```

`firestore.indexes.json`: `savedOutfits (isFavorite ASC, updatedAt DESC)` bileşik indeksi `listFavorites` sorgusu içindir. Uygulama ekranları tüm listeyi bir kez okuyup favorileri bellekte süzdüğü için normal kullanımda ek sorgu atılmaz.

## 3. Depo mimarisi

```
SavedOutfitRepository (sözleşme)
├── FirestoreSavedOutfitRepository   giriş yapmış kullanıcı
└── LocalSavedOutfitRepository       demo modu (SharedPreferences, kullanıcı başına anahtar)
SavedOutfitRepositoryFactory.forCurrentSession()
SavedOutfitsController               Ana Sayfa + Kombinler + detay/editör için ortak durum
OutfitAvailabilityService            kullanılabilirlik hesabı
OutfitComposition                    manuel kombin kuralları
```

İşlemler: `createOutfit`, `getOutfit`, `listOutfits`, `updateOutfit`, `deleteOutfit`, `setFavorite`, `listFavorites`, `findDuplicateOutfit`.

- Oluşturma ve parça değişikliğinde kullanıcının gardırobu toplu okunur; gardıropta olmayan veya başka kullanıcıya ait ID varsa `ForeignGarmentException`.
- `SavedOutfitsController` kayıtları ve gardırobu hesap başına **bir kez** okur. Sekme değişimleri bellekteki listeyi süzer, Firestore'a yeniden gitmez. Kombinler sekmesi zaten okuduğu gardırobu denetleyiciyle paylaşır.
- Hesap değişince tüm durum sıfırlanır; önceki hesap için başlamış isteklerin sonuçları yok sayılır (nesil sayacı).
- Kombin silme yalnızca kombin kaydını siler; kıyafetler ve fotoğraflar asla silinmez.

## 4. Favori sistemi

- Öneri kartındaki kalp: kombin kayıtlı değilse **otomatik kaydedilir** (`source: recommended`, varsayılan ad) ve favori yapılır; kayıtlıysa yalnızca favori durumu değişir.
- Favoriden çıkarmak kaydı silmez.
- Favori değişikliği iyimser uygulanır; depo hatası olursa arayüz eski duruma döner ve Türkçe hata mesajı gösterilir.
- İşlem sürerken aynı kombin için ikinci favori isteği engellenir.

## 5. Mükerrer kayıt önleme

- Parmak izi: sıralanmış kıyafet ID'leri. `top1, bottom1, shoe1` ile `shoe1, top1, bottom1` aynı kombindir.
- **Firestore:** Kombin ve `savedOutfitKeys/fp-{parmak izi}` dokümanı aynı transaction'da yazılır. Anahtar dokümanı yalnızca bir kez oluşturulabilir; iki cihaz aynı anda kaydetse de tek kayıt oluşur (emulator testinde gerçek transaction'larla doğrulandı). Kurallar parmak izinin gerçekten sıralı ID'ler olduğunu da denetler.
- **Demo (yerel):** Aynı kullanıcının yazma işlemleri sıraya alınır; kontrol ve yazma arasına başka işlem giremez.
- **Arayüz:** Aynı parmak izi için süren kayıt varsa ikinci dokunuş aynı işlemi bekler; birden fazla hızlı dokunuş tek kayıt oluşturur.
- Düzenlemede parçalar değişirse, başka bir kombinle çakışma tekrar kontrol edilir ve anahtar dokümanı taşınır.

### Eşzamanlı düzenleme (revision)

Her güncelleme, okunduğu `revision` değerine dayanır. Depo, kayıtlı sürüm farklıysa `SavedOutfitConflictException` döner; kurallar da yalnızca `revision == eski + 1` olan güncellemelere izin verir. Böylece başka bir cihazda (veya sekmede) açık kalmış eski bir kopya, daha yeni bir değişikliği (ör. favori) sessizce ezemez. Arayüz güncel hali yükler ve kullanıcıdan değişikliği tekrar uygulamasını ister.

## 6. Manuel kombin kuralları

`CreateOutfitScreen` (oluşturma ve düzenleme):

- Kategori filtresi: Üst Giyim, Alt Giyim, Elbise, Ayakkabı, Dış Giyim, Aksesuar; ad/renk/marka araması; fotoğraflı liste ve seçili parçaların önizlemesi.
- Geçerli temel: **üst + alt + ayakkabı** veya **elbise + ayakkabı**. Dış giyim ve aksesuar isteğe bağlıdır.
- Üst, alt, elbise, ayakkabı ve dış giyimden yalnızca bir parça seçilebilir; yeni seçim aynı kategorideki eskisinin yerini alır. Elbise seçilince üst/alt çıkarılır (ve tersi).
- Aynı parça iki kez seçilemez; tekrar dokunmak seçimi kaldırır.
- Temel kombin tamamlanmadan kaydet butonu pasiftir ve eksik olan Türkçe açıklanır.
- Kaydetmeden çıkışta onay penceresi gösterilir.

## 7. Kirli ve eksik parça davranışı

`OutfitAvailabilityService` gardırop verisinden (ID → kıyafet haritası) her seferinde hesaplar:

| Durum | Koşul |
| --- | --- |
| Giyilmeye hazır | Tüm parçalar var ve temiz |
| Kirli parça içeriyor | En az bir parça kirli |
| Eksik parça içeriyor | En az bir parça gardıroptan silinmiş (öncelikli) |
| Doğrulanamadı | Gardırop okunamadı |

- Okuma hatası asla "silinmiş" sayılmaz.
- Eksik parçası olan kombin otomatik silinmez. Adı, notu ve favori durumu değiştirilebilir; parçaları değiştirmek için eksik parça çıkarılmalı veya yerine yenisi seçilmelidir.
- Parça tekrar temizlendiğinde veya adı/fotoğrafı değiştiğinde durum otomatik güncellenir (Kombinler sekmesi her açılışta gardırobu yeniler, detay ekranından kıyafete gidip dönüldüğünde de yenilenir).
- Manuel kombinde kirli parça seçilebilir; açık uyarı gösterilir ve kombin "giyilmeye hazır" görünmez.
- **Otomatik öneriler kirli parça kullanmaz** (değişmedi).

## 8. Güvenlik kuralları

`firestore.rules`:

- Yalnızca giriş yapmış kullanıcı; `request.auth.uid == userId`.
- İzin verilen alanlar ve tipleri doğrulanır; isim 1–60 (boşluk-only değil), not ≤ 500, 2–8 benzersiz parça.
- `ownerId`, `id`, `source`, `createdAt` güncellemede değişemez.
- Oluşturmada ve parça listesi değiştiğinde her parça `users/{uid}/wardrobeItems/{id}` altında var olmalıdır (başka kullanıcının kıyafeti kaydedilemez).
- Kombin, kendi parmak izi anahtarıyla birlikte yazılmalıdır (`getAfter`); anahtar başka kombine taşınamaz, kullanılırken silinemez.
- Kombin silinirken anahtarı da aynı yazımda silinmelidir; parça listesi değişirken eski anahtar aynı yazımda kaldırılmalıdır (`existsAfter`). Böylece sahipsiz anahtar kalmaz.
- Oluşturma `revision = 0`, her güncelleme `revision = eski + 1` olmalıdır.
- Başka kullanıcının kayıtları okunamaz, değiştirilemez, silinemez. `wardrobeItems` kuralları değişmedi.

Canlıya almak için: `firebase deploy --only firestore:rules,firestore:indexes`.

## 9. Test senaryoları

| Dosya | Kapsam |
| --- | --- |
| `test/features/saved_outfits/saved_outfit_model_test.dart` | Serileştirme, doğrulama, parmak izi, manuel kombin kuralları |
| `test/features/saved_outfits/saved_outfit_repository_test.dart` | Aynı sözleşme yerel ve Firestore (fake) depoda: CRUD, favori, mükerrer, kullanıcı izolasyonu, yabancı parça, silinen parça, kıyafetlerin korunması |
| `test/features/saved_outfits/saved_outfits_controller_test.dart` | Kullanılabilirlik, tek okuma, çift dokunuş, favori geri alma, hesap değişimi, demo modu |
| `test/features/saved_outfits/saved_outfits_widgets_test.dart` | Öneri kaydetme, favori, sekmeler, boş/hata/tekrar dene, manuel editör, detay, düzenleme/silme, ana sayfa bölümü, küçük ekran |
| `firestore-tests/firestore.rules.test.mjs` | **Gerçek Firestore emulator** üzerinde güvenlik kuralları + eş zamanlı transaction'lar |

Kural testlerini yerelde çalıştırmak (Node 20+ ve Java 21 gerekir):

```bash
cd firestore-tests
npm ci
npm test
```

GitHub Actions'ta "Firestore Rules (Emulator)" işi bunu her PR'da çalıştırır. Sahte Firestore (`fake_cloud_firestore`) testleri kural testlerinin yerine geçmez; yalnızca depo davranışını sınar. Sahte Firestore transaction'ları yalıtmadığı için eş zamanlı kayıt senaryosu orada atlanır ve emulator'de gerçek transaction'larla doğrulanır.

## 10. Bilinen sınırlamalar

- Bir kombinde en fazla 8 parça olabilir (kural erişim bütçesi).
- Eksik parçalı bir kombinin parçaları, eksik parça çıkarılmadan değiştirilemez.
- Arama kombin adı, not ve parça adlarında yapılır; sayfalama yoktur (kişisel kombin sayıları için yeterli).
- Uygulama açıkken başka bir cihazdan yapılan değişiklikler, Kombinler sekmesinde aşağı çekip yenileyince görünür (canlı dinleme yok).
- "Bugün Giydim", kullanım geçmişi, bildirimler, alışveriş ve yapay zekâ bu commit'in kapsamında değildir.
