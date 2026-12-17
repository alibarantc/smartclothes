# SmartClothes 0.1.0 — MVP Yayın Kontrol Listesi

Bu belge 0.1.0 yayın adayının durumunu, kalan engelleri ve yayın adımlarını tutar.

**Durum işaretleri:**
- ✅ doğrulandı
- ⚠️ yapıldı ama cihazda veya mağazada doğrulanmadı
- ❌ eksik
- 🔒 erişim gerekiyor (mağaza hesabı, imzalama, Firebase projesi)
- ❓ doğrulanmalı

**Engel sütunu:**
- **Beta:** TestFlight veya Play test kanalına yüklemeyi engeller.
- **Genel:** mağazada genel yayını engeller.

Son güncelleme: 15 Aralık 2026 (Commit #22). Mağaza kuralları resmi belgelerden bu tarihte kontrol edildi; yüklemeden önce yeniden bakılmalı.

## 1. Sürüm

| Madde | Durum |
|---|---|
| Kullanıcıya görünen sürüm | ✅ `pubspec.yaml`: `version: 1.0.0+1` (App Store ilk sürümü için 0.1.0'dan yükseltildi) |
| Derleme numarası | 🔒 Play Console ve App Store Connect geçmişine erişim yok. Hiç yükleme yapılmadıysa `1` doğru. Önceden yükleme yapıldıysa son yüklenenden büyük olmalı: `--build-number N` veya `pubspec.yaml` içinde `0.1.0+N`. |
| Sürüm etiketi `v0.1.0` | ⏸ Ayrı yayın onayı bekleniyor |

## 2. Yayın yapılandırması

| Madde | Android | iOS | Engel |
|---|---|---|---|
| Uygulama kimliği | ✅ `com.alibarantc.smartclothes` | ✅ `com.alibarantc.smartclothes` | — |
| Görünen ad | ✅ `SmartClothes` (önceden `smartclothes`) | ✅ `SmartClothes` | — |
| İkon | ✅ Marka ikonu (geometrik "S"): eski cihazlar için yuvarlatılmış kare, Android 8+ uyarlanabilir ikon, temalı (monokrom) ikon; bildirimler için ayrı beyaz siluet | ✅ Aynı ikon, 1024 px, alfa kanalı yok | — |
| Açılış ekranı | ⚠️ Flutter varsayılanı (düz arka plan) | ⚠️ Flutter varsayılanı (LaunchScreen) | — |
| Konum izni | ✅ Yalnızca yaklaşık konum (`ACCESS_COARSE_LOCATION`); arka plan konumu yok | ✅ Yalnızca uygulama açıkken; "her zaman" izni kodu derlemeden çıkarıldı (Podfile) | — |
| Fotoğraf | ✅ Galeriden seçim; ek depolama izni tanımlı değil | ✅ Fotoğraf arşivi metni; kamera metni eklendi (image_picker mağaza kuralı gereği) | — |
| Bildirimler | ✅ `POST_NOTIFICATIONS`, açılışta geri yükleme; tam zamanlı alarm izni yok | ✅ Çalışırken izin isteniyor | — |
| Mağaza bağlantıları | ✅ `https` için `queries` tanımlı | ✅ Ek anahtar gerekmez | — |
| Release imzalama | ⚠️ `android/key.properties` varsa yükleme anahtarıyla imzalanıyor; yoksa debug anahtarıyla (Play kabul etmez) | 🔒 Sertifika ve provisioning profili yok | Beta + Genel |
| Hedef API (Play) | ⚠️ `compileSdk` ve `targetSdk` 36 yapıldı; Flutter 3.24 ve AGP 8.1 ile derleme CI'da doğrulanıyor | — | Beta + Genel |
| Bildirim R8 kuralları | ✅ `proguard-rules.pro` (Gson) ve `res/raw/keep.xml` (bildirim ikonu); ⚠️ release cihazda zamanlanmış bildirim denenmedi | — | Beta |
| iOS cihaz ve yön | — | ✅ Yalnızca iPhone, dikey (iPad ekran görüntüsü gerekmez; iPad'de iPhone uygulaması olarak açılır). iPad desteği sonradan eklenebilir, ama yayımlandıktan sonra kaldırılamaz. | — |
| iOS en düşük sürüm | — | ✅ iOS 13.0 (Firebase 11 şartı); Podfile, proje ve AppFrameworkInfo aynı | — |
| Şifreleme beyanı | — | ✅ `ITSAppUsesNonExemptEncryption = false` (yalnızca sistem HTTPS'i) | — |
| Derleme SDK'sı (Apple) | — | ⚠️ CI `macos-26` imajında derliyor; `xcodebuild -version` adımı CI günlüğüne yazıyor | Beta + Genel |

### Uygulama kimliği (karar gerekiyor)

Kimlik mağazada yayımlandıktan sonra değiştirilemez. Bu yüzden seçimi geliştiriciye bırakıldı; örnek biçim `com.<alan-adın>.smartclothes`. Seçildiğinde değişecek yerler:

- `android/app/build.gradle`: `namespace` ve `applicationId`.
- `android/app/src/main/kotlin/.../MainActivity.kt`: paket yolu.
- `ios/Runner.xcodeproj/project.pbxproj`: `PRODUCT_BUNDLE_IDENTIFIER` (3 yer).
- Firebase'de yeni kimlikle Android ve iOS uygulaması kaydı, ardından `firebase.env.json` değerleri.

## 3. Firebase

| Madde | Durum |
|---|---|
| Bağlantı yöntemi | ✅ Proje değerleri derleme zamanında `--dart-define-from-file=firebase.env.json` ile veriliyor; repoda değer yok (`firebase.env.example.json` yalnızca anahtar adları). Önceki kod Firebase'i hiçbir zaman başlatmıyordu; release'te gerçek hesap imkânsızdı. Bu düzeltildi. |
| Eksik veya yarım ayarda davranış | ✅ Firebase başlatılmıyor, uygulama demo modunda açılıyor, giriş/kayıt/şifre ekranları "yapılandırılmamış" kartını gösteriyor (testli). Konsola yalnızca eksik anahtar adları yazılıyor. |
| Auth / Firestore / Storage'ın hedef projeye bağlanması | 🔒 Firebase projesine erişim yok; gerçek projeyle çalıştırılmadı |
| E-posta/şifre girişinin etkin olması | 🔒 Firebase Console → Authentication → Sign-in method |
| Storage faturalandırması | 🔒 Yeni projelerde Storage paketi için Blaze planı gerekebilir; Console'da doğrulanmalı (bkz. `docs/firebase-setup.md` §7) |
| Kural testleri (emülatör) | ✅ Firestore ve Storage, 87/87 |
| Kuralların ve indekslerin dağıtımı | ⏸ Ayrı onay bekleniyor. Komut: `firebase deploy --only firestore:rules,firestore:indexes,storage --project <id>` |
| İndekslerin sorgularla eşleşmesi | ❓ Emülatör indeks istemez; gerçek projede ilk sorgularda "index required" hatası gelmediği kontrol edilmeli |

## 4. Derleme çıktıları ve imzalama

| Çıktı | Durum |
|---|---|
| Android debug APK | CI (`smartclothes-debug.apk`) |
| Android release AAB | CI (`smartclothes-release-ci-debugsigned.aab`). **Debug anahtarıyla imzalı, Play'e yüklenemez**; release yapılandırmasının (R8, API 36) derlendiğini gösterir. |
| iOS release arşivi | CI (`smartclothes-ios-unsigned.xcarchive`). **İmzasız**; `.ipa` üretilmez, TestFlight'a yüklenemez. |
| İmzalı iOS IPA → TestFlight | Codemagic `ios-testflight` iş akışı (`codemagic.yaml`, `docs/codemagic-ios.md`). 🔒 Codemagic hesabı kurulunca çalıştırılabilir. |
| İmzalı AAB / IPA | 🔒 İmzalama erişimi yok |

### Android imzalama adımları

1. Yükleme anahtarı oluştur (repo dışında sakla):
   ```bash
   keytool -genkey -v -keystore ~/smartclothes-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. `android/key.properties` dosyasını oluştur (git-ignored):
   ```properties
   storeFile=/mutlak/yol/smartclothes-upload.jks
   storePassword=...
   keyAlias=upload
   keyPassword=...
   ```
3. Derle:
   ```bash
   flutter build appbundle --release --dart-define-from-file=firebase.env.json
   ```
4. Play Console'da uygulamayı oluştur ve Play App Signing'i etkinleştir.
5. İlk AAB'yi **dahili test** kanalına yükle. Anahtar dosyasını ve şifreleri parola yöneticisinde yedekle.

### iOS imzalama adımları

1. Apple Developer hesabında bundle kimliğini kaydet (kimlik kararı sonrası).
2. Xcode'da Runner → Signing & Capabilities → Team seç; otomatik imzalama yeterli.
3. App Store Connect'te uygulama kaydını oluştur.
4. Derle:
   ```bash
   flutter build ipa --release --dart-define-from-file=firebase.env.json
   ```
5. `build/ios/ipa` çıktısını Transporter veya Xcode Organizer ile yükle.
6. TestFlight'ta önce dahili testçilere aç. Dış testçiler Beta App Review gerektirir.

## 5. Mağaza gereklilikleri (resmi belgelerden)

| Gereklilik | Kaynak | Durum | Beta | Genel |
|---|---|---|---|---|
| Play: yeni uygulamalar 31 Ağustos 2026'dan beri API 36'yı hedeflemeli | [Play Console Yardım](https://support.google.com/googleplay/android-developer/answer/11926878) | ⚠️ 36 yapıldı; cihazda denenmedi | Engel | Engel |
| Play: `com.example` paket adı kabul edilmez; kalıcı kimlik gerekir | Play Console | ✅ `com.alibarantc.smartclothes` | — | — |
| Play: uygulamada hesap açılabiliyorsa uygulama içinden **ve** web bağlantısıyla hesap/veri silme talebi; Data safety formunda beyan | [Hesap silme gereklilikleri](https://support.google.com/googleplay/android-developer/answer/13327111) | ✅ Uygulama içi silme var (Profil → Hesabı Sil). ⚠️ Web silme sayfası hazır (`site/delete-account.html`), yayınlanmadı | ❓ | Engel (web bağlantısı) |
| Play: gizlilik politikası URL'si ve Data safety formu (e-posta, fotoğraf, yaklaşık konum) | Play Console → Uygulama içeriği | ⚠️ Metin hazır (`site/privacy.html`); yer tutucular doldurulup yayınlanmalı (`docs/app-store-listing.md`) | ❓ | Engel |
| Play: 13 Kasım 2023'ten sonra açılmış **kişisel** geliştirici hesabında üretime geçmeden önce en az 12 testçiyle 14 gün kesintisiz kapalı test | [Test gereklilikleri](https://support.google.com/googleplay/android-developer/answer/14151465) | 🔒 Hesap türü bilinmiyor | — | Engel (kişisel hesapsa) |
| Apple: hesap açılabilen uygulamada, hesap silmeyi uygulama içinden başlatabilme | [Offering account deletion](https://developer.apple.com/support/offering-account-deletion-in-your-app) | ✅ Profil → Hesabı Sil: şifre doğrulanır, Firestore verileri ve Storage fotoğrafları silinir, ardından Firebase hesabı silinir (emülatörde kurallarla test edildi). ❓ Gerçek Firebase projesinde denenmeli. | — | — |
| Apple: 28 Nisan 2026'dan beri Xcode 26 ve iOS 26 SDK ile derleme | [SDK minimum requirements](https://developer.apple.com/news/upcoming-requirements/?id=04282026a) | ⚠️ CI `macos-26` imajı; Xcode sürümü CI günlüğünde | Engel | Engel |
| Apple: gerekçeli API'ler için gizlilik bildirimi (privacy manifest) | [Required reason API](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) | ✅ Uygulama düzeyinde `ios/Runner/PrivacyInfo.xcprivacy` eklendi: izleme yok, toplanan veri türleri beyan edildi; uygulama kodu gerekçeli API kullanmıyor. Kullanılan eklentilerin (shared_preferences, path_provider, image_picker, geolocator, url_launcher, flutter_local_notifications) ve Firebase SDK'nın kendi bildirimleri var. ❓ İlk yüklemede App Store Connect e-postası kontrol edilmeli. | ❓ | ❓ |
| Apple: gizlilik politikası URL'si, App Privacy bilgileri, güncel yaş derecelendirmesi soruları | App Store Connect | ⚠️ Politika, destek sayfası, mağaza metinleri, yaş derecelendirmesi yanıtları ve ekran görüntüleri hazır (`site/`, `docs/app-store-listing.md`); yer tutucular doldurulup site yayınlanmalı | Dış test için gerekli | Engel |
| Open-Meteo: ücretsiz API yalnızca ticari olmayan kullanım için; günde 10.000'den az çağrı; CC BY 4.0 atıf | [Open-Meteo Terms](https://open-meteo.com/en/terms) | ⚠️ Atıf uygulamada var ("Hava verisi: Open-Meteo.com (CC BY 4.0)"); istekler önbellekli. Uygulama ücretli olursa veya reklam veya abonelik eklenirse ücretli plan gerekir. | ❓ Ücretsiz beta için uygun görünüyor | Karar gerekiyor |

## 6. Cihaz testleri

**Durum: 🔒 çalıştırılamadı.** Bu ortamda gerçek cihaz veya Android/iOS emülatörü yok (KVM ve Android SDK yok). Aşağıdaki sonuçlar otomatik testlerden; cihaz sütunu yayın öncesi doldurulmalı.

| Senaryo | Otomatik test | Android cihaz | iOS cihaz |
|---|---|---|---|
| Demo: giriş → stil seçimi → katalog → fotoğraflı kıyafet → öneri → kaydet → Bugün Giydim → Geri Al → geçmiş | ✅ `test/release/mvp_journey_test.dart` (gerçek uygulama kökünden, yalnızca platform kanalları taklit) | ☐ | ☐ |
| Gerçek hesap: kayıt → aynı yolculuk → çıkış/giriş sonrası verinin gelmesi | 🔒 Firebase projesi yok | ☐ | ☐ |
| Bağlantı kesilmesi: hava durumu son veriyi gösterir; Firestore çevrimdışı yazıp sonra eşitler | ✅ Hava durumu testleri; Firestore 🔒 | ☐ | ☐ |
| Hesap değiştirme (demo → gerçek, A → B); önceki hesabın verisi görünmez | ✅ `test/features/account_switch/` | ☐ | ☐ |
| Konum izni reddi → şehir seçme ve yeniden deneme | ✅ `weather_card_test`, `weather_controller_test` | ☐ | ☐ |
| Bildirim izni reddi → plan yok, ayarlar bağlantısı | ✅ `notification_test` | ☐ | ☐ |
| Bildirimden açılan ekranda düzenleyicideki bilgilerin korunması | ✅ `notification_unsaved_edits_test` | ☐ | ☐ |
| Zamanlanmış bildirimin release derlemede gelmesi (R8) | — | ☐ **önemli** | ☐ |
| Alışveriş geçmişi sayfalama ve bütçe toplamı | ✅ `shopping_repository_test`, `shopping_services_test` | ☐ | ☐ |
| Android 15+ kenardan kenara görünüm (API 36 hedefi): üst ve alt çubuk taşmaları | — | ☐ **önemli** | — |
| Mağaza bağlantısının harici tarayıcıda açılması | ✅ widget testleri | ☐ | ☐ |

Önerilen cihazlar: Android 16 (veya en yeni) bir telefon ve Android 10–12 arası eski bir telefon; iOS 26 bir iPhone. Her senaryo için cihaz modelini, işletim sistemi sürümünü ve sonucu bu tabloya yaz.

## 7. Otomatik doğrulama (Commit #22)

Sonuçlar PR açıklamasında ve CI bağlantılarında. Yerelde:

- `flutter analyze --fatal-infos`
- `flutter test`
- Firestore ve Storage emülatör kural testleri

## 8. Önceki sürüme dönüş planı

- **Uygulama (Play):**
  - Kademeli dağıtımı durdur ("Halt rollout").
  - Önceki sürüm numarası geri yüklenemez; düzeltme daha büyük bir derleme numarasıyla yayımlanır.
  - Test kanallarında önceki derleme yeniden etkinleştirilebilir.
- **Uygulama (TestFlight):** Sorunlu derlemeyi "Expire Build" ile kapat. Testçiler önceki derlemeye TestFlight'tan dönebilir.
- **Firebase kuralları ve indeksleri:**
  - Dağıtımdan önce `git tag` ile işaretlenen önceki sürümün `firestore.rules`, `storage.rules` ve `firestore.indexes.json` dosyalarını geri al.
  - Aynı `firebase deploy` komutuyla yeniden dağıt.
  - Firebase Console → Rules sekmesindeki geçmişten de önceki kural sürümü yayımlanabilir.
- **Veri biçimi:** 0.1.0 mevcut belge biçimlerini değiştirmiyor, bu yüzden geri dönüşte veri taşıma gerekmez.
- **Karar sahibi ve süre:** Kritik bir hata (veri kaybı, başka hesabın verisinin görünmesi, açılışta çökme) bulunduğunda dağıtım hemen durdurulur.

## 9. Yayın onayı bekleyen adımlar

Bu commit bunların hiçbirini yapmadı:

- [ ] Uygulama kimliği kararı ve değişikliği
- [ ] Firebase kurallarını ve indekslerini canlı projeye dağıtma
- [ ] İmzalı AAB'yi Play dahili test kanalına yükleme
- [ ] İmzalı IPA'yı TestFlight'a yükleme
- [ ] `v0.1.0` sürüm etiketi
