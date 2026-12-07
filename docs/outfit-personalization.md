# Commit #13 — Kişiselleştirilmiş kombin önerileri

Bu sürüm #12'nin **kullanıcının kendi temiz kıyafetlerine dayanan** kombin oluşturma motorunu korur, yalnızca sonuçların puanlamasını kişiselleştirir. Yapay zekâ veya hava durumu API'si kullanılmaz.

## Sinyaller ve puanlar

1. **Stil etiketleri:** `ClothingItem.styles`, kullanıcının kıyafetine seçtiği `ClothingStyle` etiketleridir. Alan opsiyoneldir; eski kayıtlar boş etiket kümesiyle açılır. Kıyafet ekleme/düzenleme ekranında Stil Etiketleri filtre çipleri vardır.
2. **Açık stil tercihi:** `UserPreferences.styles` içindeki her etiket eşleşmesi, kıyafet başına en fazla +6 puan verir.
3. **Referans katalog profili:** En az beş **geçerli** favori referans kombin varsa `StyleProfileService` yeniden hesaplanır. Eşleşen stil etiketleri, her kıyafet için `round(8 × stil_payını)` ek puan getirir.
4. **Renk alışkanlığı:** Aynı analizde en sık görülen ilk altı renk, kıyafet `color` alanıyla birebir, büyük/küçük harf duyarsız eşleşirse `ceil(4 × renk_payını)` puan verir. Bu bonus kombin başına en fazla 12'dir.
5. **Önceki kurallar:** Kıyafet favorileri (+5), mevsim ve kullanım alanı (+3'er) ve nötr/uyumlu renkler (+4) işlemeye devam eder. Eşit puanlar kararlı kombin kimliğine göre sıralanır.

Bir kıyafetin birden fazla stil etiketi varsa en yüksek eşleşme bonusu uygulanır. Sonuçların içinde "Tarz tercihlerinle uyumlu" ve "Sevdiğin renkler" gerekçeleri yalnızca gerçekten eşleşmişse gösterilir. Kişiselleştirme verisi yoksa eski sıralama korunur.

## Kullanıcı akışı

Kullanıcının `PreferencesStore` cihaz içi tercihleri ve güncel gardırobu Kombinler ekranı açıldığında veya **Kombinleri Yenile** denildiğinde yeniden okunur. Profilden güncellenen stil tercihleri, favori referanslar ve kıyafet etiketleri sonraki okuma ile öneri sırasını etkiler.

**Veri güvenliği:** Başka hesaba ait ve kirli kıyafetler uygun kombin adayı hâline gelmez; kişiselleştirme bunları geri getirmez. Öneriler kullanıcı hesabına göre üretilir, yeni ürün icat edilmez ve kalıcı ikinci bir stil profili yaratılmaz.

**Firebase:** Firestore metadata kuralları opsiyonel `styles` dizisini sadece tanımlı stil değerleriyle sınırlar. Depolama kurallarının canlıya alınması ve gerçek cihazda Firebase oturumu ayrıca yapılandırma gerektirir. Repo commit'i Firebase kurallarını otomatik yayınlamaz.

## Doğrulama

`flutter analyze --fatal-infos` ve `flutter test` GitHub Actions ile çalıştırılmalı; Android/iOS derlemeleri ayrıca kontrol edilmeli.
