# Commit #14 — Konum ve hava durumuna duyarlı kombin önerileri

Bu sürüm, Commit #12'deki temiz kıyafet tabanlı kombin motorunu ve Commit #13'teki stil kişiselleştirmesini koruyarak **canlı hava durumunu** sıralamaya ekler. Hava verisi yoksa veya 6 saatten eskiyse sonuçlar ve sıralama Commit #13 ile birebir aynıdır.

## 1. Servis mimarisi

```
lib/features/weather/
├── models/
│   ├── weather_condition.dart   WMO kodu → Türkçe durum, ikon
│   ├── weather_model.dart       API/cache ayrıştırma, doğrulama
│   ├── weather_location.dart    Cihaz konumu / seçilen şehir, cache anahtarı
│   └── weather_context.dart     Puanlamaya giren veri (≤ 6 saat)
├── services/
│   ├── location_service.dart    Geolocator, tek seferlik ön plan konumu
│   ├── weather_service.dart     Open-Meteo Forecast istemcisi
│   ├── geocoding_service.dart   Open-Meteo Geocoding istemcisi
│   └── weather_location_store.dart  Konum tercihi (hesap bazlı)
├── repositories/
│   └── weather_repository.dart  30 dk cache, offline fallback, istek birleştirme
├── controllers/
│   └── weather_controller.dart  Ana sayfa + Kombinler için ortak durum
└── presentation/
    ├── weather_card.dart        Ana sayfa kartı
    └── city_search_sheet.dart   Şehir arama bottom sheet'i

lib/features/outfits/services/weather_scoring_service.dart  Hava puanlaması
```

Akış: `WeatherCard` → `WeatherController` → (`LocationService` veya kayıtlı şehir) → `WeatherRepository` → `OpenMeteoWeatherService`. `OutfitsScreen` aynı controller'ı dinler ve `weatherContext` değerini `OutfitRecommendationService.recommend(weather: ...)` parametresine verir. Tüm bağımlılıklar enjekte edilebilir; testler gerçek GPS, internet veya Firebase kullanmaz.

Ana sayfa hava isteğini beklemez: kart kendi başına yüklenir ve ilk kare çizildikten sonra başlatılır.

## 2. API kullanımı

API anahtarı gerekmez.

**Hava durumu:** `GET https://api.open-meteo.com/v1/forecast`

| Parametre | Değer |
| --- | --- |
| `latitude`, `longitude` | 2 ondalığa yuvarlanmış (~1 km) |
| `current` | `temperature_2m, apparent_temperature, relative_humidity_2m, precipitation, weather_code, wind_speed_10m` |
| `daily` | `temperature_2m_min, temperature_2m_max` |
| `timezone` | `auto` |
| `forecast_days` | `1` |
| `wind_speed_unit` | `kmh` |

**Şehir arama:** `GET https://geocoding-api.open-meteo.com/v1/search?name=...&count=10&language=tr&format=json`. 2 karakterden kısa aramalar istek göndermez. Sonuç yoksa `results` alanı gelmez; boş liste olarak işlenir.

**Hata yönetimi:** 10 sn (hava) / 8 sn (arama) HTTP timeout. 200 dışı yanıtlar `WeatherException(http, statusCode)`; bozuk JSON veya eksik `current.temperature_2m` → `invalidData`; bağlantı hataları → `network`. Opsiyonel alanlar eksik veya mantıksızsa (ör. nem > 100, negatif yağış) `null` kalır; uydurma varsayılan kullanılmaz. Min > max gibi çelişkili günlük değerler gösterilmez.

**WMO kodları:** 0–1 Güneşli, 2 Parçalı bulutlu, 3 Bulutlu, 45/48 Sisli, 51–57/61–67/80–82 Yağmurlu, 71–77/85–86 Karlı, 95/96/97/99 Fırtınalı. Diğer kodlar “Bilinmiyor” olarak kalır. Her kodun ayrıntılı Türkçe açıklaması da vardır (ör. 63 → “Orta şiddetli yağmur”).

**Kullanım koşulları ve kaynak belirtimi:** Open-Meteo'nun ücretsiz API'si yalnızca ticari olmayan kullanım içindir (günlük 10.000, saatlik 5.000, dakikalık 600 çağrı sınırı). Veriler CC BY 4.0 lisanslıdır; kartta “Hava verisi: Open-Meteo.com (CC BY 4.0)”, şehir aramasında “Şehir araması: Open-Meteo Geocoding API” ibaresi gösterilir. Uygulama abonelik veya reklam içerecek şekilde ticarileşirse ücretli Open-Meteo planına geçilmelidir. 30 dk cache ve istek birleştirme, sınırların çok altında kalmayı sağlar.

## 3. Android ve iOS izinleri

- **Android** (`android/app/src/main/AndroidManifest.xml`): `ACCESS_COARSE_LOCATION` (yaklaşık konum) ve `INTERNET`. `ACCESS_FINE_LOCATION` ve `ACCESS_BACKGROUND_LOCATION` **istenmez**.
- **iOS** (`ios/Runner/Info.plist`): yalnızca `NSLocationWhenInUseUsageDescription` (Türkçe açıklama). “Always” izni ve arka plan modu yoktur.
- Konum yalnızca kullanıcı “Konumumu kullan” dediğinde veya bu tercihi daha önce yaptıysa uygulama açılırken bir kez alınır (`LocationAccuracy.low`, 12 sn zaman sınırı). Konum akışı (stream) veya arka plan takibi yoktur.
- Durumlar: konum servisleri kapalı → “Konum ayarları”; izin reddedildi → “Tekrar dene”; kalıcı reddedildi → “Ayarları aç” (`Geolocator.openAppSettings`). Her durumda “Şehir seç” seçeneği sunulur. İzin reddedilirse tercih kaydedilmez, uygulama açılışta tekrar izin istemez.

## 4. Manuel şehir seçimi

- Kart üzerindeki “Şehir seç” veya “Değiştir” bottom sheet açar. Türkçe karakterler (İ, ş, ğ, ü…) olduğu gibi gönderilir; API büyük/küçük harf ve aksan duyarsızdır.
- Aynı isimli yerler il/bölge ve ülkeyle ayrılır (ör. “Kale · Malatya, Türkiye” / “Kale · Denizli, Türkiye”).
- Yazma sırasında 400 ms debounce uygulanır. Her aramaya artan bir istek numarası verilir; eski bir istek geç dönerse yeni sonuçların üzerine yazmaz.
- Seçilen şehir `SharedPreferences` içinde hesap kimliğine göre saklanır (`smartclothes.weather.v1.<kimlik>.mode/.city`).
- “Mevcut konumumu kullan” seçeneği otomatik konuma geri döner ve kayıtlı şehri siler.
- Şehir değişince hava ve kombin önerileri hemen güncellenir.
- Kullanıcı hiçbir seçim yapmadıysa kart yalnızca seçim ister; varsayılan bir şehir veya sıcaklık gösterilmez.

## 5. Cache ve offline davranışı

| Kural | Davranış |
| --- | --- |
| Geçerlilik | Aynı yer için 30 dakika; bu sürede istek atılmaz |
| Yer değişikliği | Farklı şehir veya ~11 km'den fazla konum değişimi cache'i kullanmaz |
| Eş zamanlı istek | Aynı hesap + yer için tek istek, sonuç paylaşılır |
| Hızlı şehir değişimi | Cache'e yalnızca en son istenen yerin yanıtı yazılır; geç dönen eski istek yeni şehrin kaydını ezemez |
| Manuel yenileme | Karttaki yenile butonu cache'i atlar |
| İnternet yok / timeout / 5xx | Aynı yerin son başarılı verisi “Çevrimdışı” etiketi ve güncelleme saatiyle gösterilir |
| 4xx hatası | Eski veriye düşülmez, hata gösterilir |
| > 6 saat eski veri | Kartta görünür (“kombin önerilerinde kullanılmıyor”), puanlamaya girmez |
| Cache yok | Kombin motoru Commit #13 gibi normal çalışır |
| Hesap değişimi | Cache ve şehir tercihi kimlik bazlıdır; hesaplar birbirinin verisini görmez |

## 6. Hava durumu puanlama tablosu

Puanlar `WeatherScoreWeights` sınıfında merkezi sabitlerdir ve mevcut kombin puanına eklenir. Hissedilen sıcaklık esas alınır, yoksa gerçek sıcaklık kullanılır. Aralıkların alt sınırı dahil, üst sınırı hariçtir; kesirli değerler de (ör. 9,5 °C) tek bir aralığa düşer.

| Aralık | Sıcaklık | Hedef sıcak tutma (üst/alt/elbise/ayakkabı) | Dış giyim |
| --- | --- | --- | --- |
| freezing | t < 0 | 3–5 | Kalın (≥4) **+8**, diğer +3, yoksa **−6** |
| cold | 0 ≤ t < 10 | 3–5 | Varsa **+5**, yoksa −3 |
| cool | 10 ≤ t < 17 | 2–4 | Hafif/orta katman (≤4 veya bilinmiyor) **+3** |
| mild | 17 ≤ t < 24 | 1–3 | Kalın (≥4) −3 |
| warm | 24 ≤ t < 30 | 1–2 | Orta/kalın (≥3) −6, hafif −2 |
| hot | t ≥ 30 | 1–2 | Orta/kalın (≥3) **−12**, hafif −4 |

Parça başına (dış giyim hariç):

| Sinyal | Puan |
| --- | --- |
| Bilinen sıcak tutma hedef aralıkta | +4 |
| Hedeften 2+ seviye uzak | −4 |
| Sıcak tutma bilinmiyor, mevsim etiketi uygun | +2 |
| Sıcak tutma bilinmiyor, yalnızca zıt mevsim etiketli | −2 |
| Sıcak/çok sıcak havada “Nefes alır” | +2 |

Ek koşullar:

| Koşul | Kural | Puan |
| --- | --- | --- |
| Yağmur (kod veya ≥ 0,2 mm yağış) | Su geçirmez dış giyim / yağmurluk | +6 |
| | Su geçirmez ayakkabı veya bot | +3 |
| | Açık ayakkabı (sandalet) | −6 |
| Kar | Bot | +6 |
| | Kalın dış giyim (≥4) | +6 |
| | Açık ayakkabı | −8 |
| Kuvvetli rüzgar (≥ 30 km/sa) | Rüzgar geçirmez dış giyim | +5 |

Sıcak tutma değeri yoksa alt türden varsayılan alınır: Tişört 1, Gömlek 2, Kazak 4, Sweatshirt 3, Mont/Kaban 5, Ceket 3, Yağmurluk 2, Bot 4, Spor ayakkabı 2, Sandalet 1, Klasik ayakkabı 2. Alt tür de yoksa değer “bilinmiyor” kalır.

**Dış giyim adayları:** Önceden yalnızca kış/sonbahar filtresinde dış giyim ekleniyordu. Artık hava soğuk/serinse, yağmur, kar veya kuvvetli rüzgar varsa da kullanıcının temiz dış giyimleri aday olur; en yüksek puanlı olan seçilir. Yalnızca hava nedeniyle eklenen katman, puanı düşürüyorsa eklenmez.

**Sıra:** Hava puanı tüm kombinler oluşturulurken hesaplanır, ardından sıralanıp ilk 5 seçilir. Eşit puanlar kararlı ID sırasıyla çözülür.

**Açıklamalar:** “Bugünkü sıcaklığa uygun”, “Soğuk hava için katmanlı kombin”, “Sıcak hava için hafif parçalar”, “Yağmurlu havaya uygun”, “Karlı havaya uygun”, “Rüzgarlı havaya uygun” yalnızca ilgili sinyal gerçekten oluştuysa gösterilir. En iyi kombinin hava puanı negatifse “en uygun alternatifler gösteriliyor” uyarısı, hava dış giyim gerektirdiği halde temiz dış giyim yoksa ayrıca bilgilendirme gösterilir.

**Korunan kurallar:** Yalnızca oturumdaki kullanıcının ve yalnızca temiz kıyafetler; manuel mevsim ve kullanım filtreleri hava puanlamasından önce uygulanır ve geçersiz kılınmaz; stil, renk ve favori puanları aynen devam eder.

## 7. Yeni kıyafet metadata alanları

`ClothingItem` içine **opsiyonel** alanlar eklendi; formda katlanmış “Hava durumu özellikleri (isteğe bağlı)” bölümünde düzenlenir.

| Alan | Tip | Not |
| --- | --- | --- |
| `subtype` | `ClothingSubtype?` | Üst: tişört, gömlek, kazak, sweatshirt · Dış: mont/kaban, ceket, yağmurluk · Ayakkabı: bot, spor, sandalet, klasik. Kategoriyle uyuşmayan değer yok sayılır. |
| `warmthLevel` | `int?` (1–5) | Aralık dışı veya kesirli değer yok sayılır |
| `isWaterproof` | `bool?` | `null` = bilinmiyor |
| `isWindproof` | `bool?` | `null` = bilinmiyor |
| `isBreathable` | `bool?` | `null` = bilinmiyor |

- Alanlar yalnızca kullanıcı belirttiyse JSON/Firestore'a yazılır. Eski kayıtlar değişmeden açılır.
- Seçili olmayan bir özellik “hayır” değil “bilinmiyor” demektir; puanlamada doğrulanmış bilgi gibi kullanılmaz.
- Kıyafet adından özellik çıkarımı yapılmaz.
- `firestore.rules` yeni alanları opsiyonel olarak kabul eder ve tip/aralık doğrulaması yapar. Canlı Firebase'e uygulamak için: `firebase deploy --only firestore:rules`.

## 8. Gizlilik yaklaşımı

- Konum yalnızca ön planda, kullanıcı isteğiyle ve yaklaşık doğrulukla alınır.
- Hassas GPS koordinatları **kalıcı olarak saklanmaz ve loglanmaz**. API'ye ~1 km'ye yuvarlanmış koordinat gider; cache'te yalnızca ~11 km'ye yuvarlanmış anahtar ve hava değerleri tutulur.
- Manuel seçilen şehrin (herkese açık) koordinatları tercih olarak saklanır.
- Hata mesajları koordinat içermez; konum hata nesneleri yazdırılmaz.
- Veriler cihazda, hesap kimliği bazında tutulur; buluta gönderilmez.

## 9. Manuel cihaz testleri

1. Temiz kurulum → Ana sayfada sahte sıcaklık olmadan “Konumumu kullan / Şehir seç” görünmeli.
2. “Konumumu kullan” → izin diyaloğunda Türkçe açıklama; izin ver → sıcaklık, hissedilen, min/max, nem, rüzgar, güncelleme saati.
3. İzni reddet → “Konum izni verilmedi”; tekrar dene. Android'de iki kez reddet / iOS'ta reddet → “Ayarları aç” uygulama ayarlarını açmalı.
4. Konum servislerini kapat → “Konum servisleri kapalı”, “Konum ayarları” sistem ayarlarını açmalı.
5. Şehir ara: “İzm”, “Şanlıurfa”, “Kale” (aynı isimli yerler bölgeyle ayrılmalı). Seç → kart ve Kombinler güncellenmeli. Uygulamayı kapatıp aç → şehir hatırlanmalı.
6. “Mevcut konumumu kullan” → otomatik konuma dönmeli.
7. Uçak modu → yenile → “Çevrimdışı” ve son güncelleme saati.
8. 30 dakika içinde tekrar aç → yeni istek atılmamalı (ağ izleyicide).
9. Kombinler: soğuk havada dış giyim eklenmeli; sıcak havada kalın mont önerilmemeli; kirli kıyafet hiçbir durumda görünmemeli.
10. Küçük ekran (ör. 320 pt genişlik) ve büyük yazı tipi → taşma olmamalı.
11. Demo moduyla gerçek hesap arasında geçiş → şehir tercihleri karışmamalı.

## 10. Bilinen sınırlamalar

- Hava verisi yalnızca “şu an” içindir; saatlik/günlük tahmine göre kombin planlama yoktur.
- Kuvvetli rüzgar eşiği ortalama rüzgar hızına göredir; ani rüzgar (gust) kullanılmaz.
- Open-Meteo ücretsiz planı ticari olmayan kullanım içindir.
- Eski kıyafetlerde alt tür ve sıcak tutma bilgisi olmadığından hava puanlaması bu parçalar için yalnızca mevsim etiketine dayanır; kullanıcı bilgileri girdikçe öneriler iyileşir.
- Konum ve hava tercihleri cihaza özeldir, hesaplar arasında senkronize edilmez.
- Web platformu hedeflenmemiştir.

## Doğrulama

```bash
flutter pub get
flutter analyze --fatal-infos
flutter test
flutter build apk --debug
```

GitHub Actions (`.github/workflows/ci.yml`) bu adımları Flutter 3.24.0 ile çalıştırır.
