# Performans ve hesap izolasyonu (Commit #21)

Bu belge, hesap izolasyonu denetiminde bulunan ve düzeltilen sorunları, performans ölçüm yöntemini ve önce/sonra sonuçlarını kaydeder.

## Hesap izolasyonu

### Kurallar ↔ uygulamanın kullandığı yollar

| Veri | Firestore / Storage yolu | Kural testi |
| --- | --- | --- |
| Kıyafetler | `users/{uid}/wardrobeItems/{id}` | sahibi dışında get/list/create/update/delete reddedilir |
| Kıyafet fotoğrafı | Storage `users/{uid}/wardrobe/{itemId}/photo` | yalnızca sahibi okur/yazar/siler; listeleme yok; en çok 8 MiB, yalnızca jpeg/png/webp, başka yol yok |
| Kaydedilen kombinler | `savedOutfits`, `savedOutfitKeys` | aynı matris |
| Kullanım geçmişi | `wearHistory`, `wearKeys` | aynı matris |
| Stil Kutusu | `styleBoxWishlist`, `styleBoxFeedback` | aynı matris |
| Alışveriş | `shoppingPreferences`, `shoppingBudgets` | aynı matris |
| Kullanıcı kök belgesi ve bilinmeyen koleksiyonlar | `users/{uid}`, `users/{uid}/<diğer>` | herkese kapalı |

Testler: `firestore-tests/firestore.rules.test.mjs` (hesaplar arası matris eklendi) ve yeni `firestore-tests/storage.rules.test.mjs`. `npm test` artık Firestore ve Storage emülatörlerini birlikte başlatır (87 test).

### Bulunan ve düzeltilen sorunlar

1. **Hesap değişiminde geç gelen okuma (Kombinler).** Önceki hesabın (ör. demo) dolap okuması, gerçek hesaba geçildikten sonra tamamlanırsa `OutfitsScreen` paylaşılan denetleyicileri (kullanım geçmişi, kaydedilen kombinler, hava durumu) yeniden önceki hesaba bağlıyordu. Bu durumda yeni hesabın ekranında önceki hesabın şehri görünebiliyor, kullanım verisi kayboluyordu. Artık her yeniden yükleme bir nesil numarası taşıyor; ekran kapanmışsa veya daha yeni bir yükleme başlamışsa sonuç hiçbir şeye dokunmadan atılıyor.
2. **Hesap değişiminde geç gelen okuma (Dolabım).** Aynı ekran yeni hesaba geçtiğinde önceki hesabın geç gelen listesi ekrana yazılabiliyordu. Bir düzenlemeden sonra, eski bir okuma yenisinden sonra biterse de güncel liste eskisiyle değişebiliyordu. Aynı nesil koruması eklendi.
3. **Fotoğraf önbelleği.** Anahtarlar zaten hesap kimliğini içerdiği için başka hesaba fotoğraf gösterilmiyordu; ancak önceki hesabın fotoğrafları bellekte kalıyordu. Artık başka bir hesap için ilk yüklemede önbellek temizleniyor.
4. **Hata metinleri ve loglar.** Tanınmayan Firebase Auth hatalarında Firebase'in ham İngilizce metni gösteriliyordu; bu metin hesap veya proje ayrıntısı içerebilir. Artık yalnızca hata kodu gösteriliyor. Bildirim ve Firebase başlatma logları hata metnini değil yalnızca hata türünü yazıyor. Uygulamada uid, konum, fotoğraf yolu, bütçe veya beden loglayan başka bir satır bulunmadı. Hava durumu isteklerine konum zaten iki ondalık basamağa yuvarlanarak gidiyor.

Belge biçimlerinde değişiklik yok; mevcut kayıtlar aynen okunuyor.

### Çift dokunma ve yeniden deneme

- **Bugün Giydim:** Eşzamanlı dokunuşlar tek yazmayı paylaşıyor (mevcut test). Yeni test: ilk yazma bittikten sonra aynı kayıt kimliğiyle yeniden denendiğinde ikinci kayıt oluşmuyor, sayaçlar bir kez artıyor.
- **Geri Al:** Yeni test: iki kez dokunulduğunda kayıt bir kez siliniyor, çamaşır durumu ve sayaçlar bir kez geri alınıyor ve aynı gün yeniden kaydedilebiliyor.
- **Satın alma:** Eşzamanlı dokunuşlar zaten paylaşılıyordu. Yeni test: tamamlanan satın alma yeniden denendiğinde harcama bir kez sayılıyor ve uygulama yeniden açıldığında da geçmişte tek kayıt görünüyor.

Bu üç akışta kısmi veya çift kayıt üreten bir hata bulunmadı; davranış testlerle sabitlendi.

## Performans

### Yöntem

- Ortam: `flutter test` (flutter_tester, başsız), demo modu (SharedPreferences), 2 CPU'lu Linux, Dart 3.5.0. Gerçek cihaz veya emülatör kullanılamadı.
- Veri: belirleyici sentetik dolaplar, 20 ve 500 kıyafet (her 7. kıyafet kirli; kategoriler üst %35, alt %20, ayakkabı %15, dış giyim %15, elbise %5, aksesuar %10). 10 / 40 kullanım kaydı; 20 / 500 satın alma.
- Senaryo: uygulama açılışı (Ana Sayfa) → Dolabım → Kombinler → Ana Sayfa → Kombinler → Dolabım. Her adımda arka uca giden dolap okuma çağrıları, okunan belge sayısı, kullanım geçmişi çağrıları ve `pumpAndSettle` dahil geçen süre ölçüldü. Ayrıca Stil Kutusu analizi (5 tekrarın medyanı), satın alma geçmişinde 20'lik sayfalama ve 3024×4032 bir fotoğrafın çözülmesi ölçüldü.
- Çalıştırma: `flutter test test/perf/perf_measure_test.dart --dart-define=PERF_OUT=/tmp/perf.json`. `PERF_OUT` verilmezse bu dosya atlanır; CI'da çalışmaz.

### Darboğazlar

1. Öneri motoru her olası kombini (üst × alt × ayakkabı) tam bir öneri nesnesi olarak kuruyor, ardından tümünü sıralıyordu. 500 kıyafette bu yaklaşık 2,4 saniye sürüyordu. Motor Ana Sayfa'daki "Günün kombini" kartında ve Kombinler ekranında `build` içinde çağrıldığı için her yeniden çizimde baştan çalışıyordu.
2. Açılışta aynı dolap beş ayrı yerden okunuyordu: Ana Sayfa, Dolabım, kaydedilen kombinler, kullanım geçmişi ve hatırlatıcılar. Bu 5 çağrı ve 5 × N belge demek.
3. Fotoğraflar tam çözünürlükte çözülüyordu: 3024×4032 bir fotoğraf 56 dp'lik bir kutu için yaklaşık 46,5 MB tutuyordu.

### Düzeltmeler

- **Motor:** Her kombin için yalnızca puan hesaplanıyor ve en iyi `limit` kadarı tutuluyor (puan azalan, eşitlikte kimlik artan). Açıklamalar yalnızca seçilenler için üretiliyor. Sonuçlar eski yolla birebir aynı: `recommendation_top_k_equivalence_test.dart` 385 kombinasyonda sırayı, puanı, gerekçeleri ve sinyalleri karşılaştırıyor.
- **Ezberleme (`RecommendationMemo`):** Ana Sayfa ve Kombinler son sonucu girdilerin değerine göre saklıyor. Girdiler sahip, filtreler, limit, her kıyafetin tam kaydı, kişiselleştirme, hava ve kullanım penceresi. Herhangi bir değişiklik (düzenleme, çamaşır, giyim, filtre) yeniden hesaplatıyor.
- **Paylaşılan okuma (`CoalescingWardrobeRepository`):** Aynı hesabın aynı arka uçtaki, o anda süren dolap okumasını eşzamanlı çağıranlar paylaşıyor. Bitmiş bir okuma tekrar kullanılmıyor, bu yüzden sonraki düzenlemeler her zaman görünüyor. Bu depo üzerinden yapılan kaydet/sil işlemleri süren okumayı ayırıyor. Her çağıran kendi liste kopyasını alıyor; farklı hesaplar hiçbir okumayı paylaşmıyor.
- **Fotoğraflar:** `GarmentPhoto` kutu boyutunun en fazla iki katına (× cihaz piksel oranı) küçülterek çözüyor (`ResizeImage`, `fit`, büyütme yok). Böylece 2:1'e kadar en-boy oranlarında `BoxFit.cover` için yeterli piksel kalıyor.
- Kombinler sekmesine her girişte dolabı yeniden okuma bilinçli olarak korundu: başka ekranlarda yapılan değişikliklerin görünmesini sağlayan mekanizma bu. Artık yalnızca okuma yapılıyor, sıralama tekrarlanmıyor.

### Sonuçlar (önce → sonra)

| Adım | 20 kıyafet | 500 kıyafet |
| --- | --- | --- |
| Açılış: dolap okuma çağrısı / belge | 5 / 100 → **1 / 20** | 5 / 2500 → **1 / 500** |
| Açılış süresi | 830 → 581 ms | 4829 → **1920 ms** |
| Dolabım'a geçiş | 190 → 184 ms | 134 → 129 ms |
| Kombinler'e ilk geçiş | 273 → 221 ms | 8966 → **1921 ms** |
| Ana Sayfa'ya dönüş | 173 → 133 ms | 4421 → **155 ms** |
| Kombinler'e tekrar geçiş | 205 → 204 ms | 13600 → **214 ms** |
| Dolabım'a tekrar geçiş | 163 → 165 ms | 4510 → **150 ms** |

Kullanım geçmişi açılışta önce de sonra da 2 çağrı (bir tarih aralığı ve bir sayım); sonraki adımlarda 0.

| Ölçüm | Önce | Sonra |
| --- | --- | --- |
| Öneri motoru, tek çağrı (500 kıyafet) | ~2,4 s | ~0,6 s |
| Fotoğraf çözme, 3024×4032 | 46,5 MB (tam boy) | 0,32 MB (küçük resim) |
| Stil Kutusu analizi, 20 / 500 | 10 / 109 ms | 14 / 99–143 ms |
| Satın alma geçmişi, 20 / 500 (sayfa medyanı / toplam) | 2,1 ms / 2,3 ms – 63 ms | 8–11 ms / 2,8–3,4 ms – 94–115 ms |

Stil Kutusu ve satın alma kodu bu committe değişmedi. Satın alma ölçümü, uygulama kodu eski haline döndürülerek aynı ortamda üç kez tekrarlandı ve 7,7–10 ms / 94–97 ms çıktı. Yani buradaki fark ortamdaki gürültü ve ısınma farkıdır, gerileme değildir. Satın alma geçmişi zaten sayfalı (20'lik) okunuyor ve 500 kayıtta sayfa başına ~3 ms sürüyor; bu yüzden dokunulmadı.

### Regresyon testleri

- `test/features/performance/read_and_render_regression_test.dart`: paylaşılan okuma (tek arka uç çağrısı, bağımsız kopyalar, düzenleme sonrası tazelik, kaydetme sonrası eski okumanın gösterilmemesi, hesaplar arası paylaşım olmaması, hata durumu), ezberleme (aynı girdi → tek hesap; her değişiklik → yeni hesap ve motorla aynı sonuç; başka sahip), küçük resim boyutu ve hesap değişiminde fotoğraf önbelleğinin boşalması.
- `test/features/account_switch/late_results_test.dart`: demo → gerçek hesap geçişinde geç gelen okuma, Kombinler'de (aynı ekran ve yeni ekran) ve Dolabım'da.
- `test/features/outfits/recommendation_top_k_equivalence_test.dart`: hızlı motor = eski sıralama.
- Bildirimden ekran açılırken kaydedilmemiş düzenlemelerin korunması mevcut `notification_unsaved_edits_test.dart` ile kapsanıyor ve geçiyor.

### Bu ortamda doğrulanamayanlar

- Gerçek Android/iOS cihazda veya emülatörde ölçüm yapılamadı; süreler başsız test ortamına aittir ve göreli karşılaştırma içindir.
- Firestore okuma sayıları demo (yerel) depoyla ölçüldü. Uygulamanın Firestore deposu, aynı arayüz ve aynı paylaşım katmanı üzerinden çağrılır, ancak gerçek bir Firebase projesine karşı çalıştırılmadı.
- Liste kaydırma akıcılığı (kare süreleri) cihazda ölçülemedi; fotoğraf etkisi çözülen bellek ve çözme süresi üzerinden ölçüldü.
