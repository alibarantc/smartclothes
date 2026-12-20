# Codemagic ile iOS → TestFlight

SmartClothes iOS sürümü Windows'tan, Codemagic'in macOS makinelerinde derlenip TestFlight'a yüklenir. İş akışı: `codemagic.yaml` → `ios-testflight`.

| Ayar | Değer |
|---|---|
| Bundle kimliği | `com.alibarantc.smartclothes` |
| Sürüm | `pubspec.yaml` içindeki sürüm (`1.0.0`); derleme numarası = TestFlight'taki son numara + 1 |
| Flutter | 3.24.0 (GitHub Actions CI ile aynı) |
| Xcode | `latest` (App Store, Nisan 2026'dan beri Xcode 26 / iOS 26 SDK istiyor) |
| İmzalama | Otomatik: `ios_signing` + `distribution_type: app_store` |
| Yayın | TestFlight'a yükleme **açık**, App Store incelemesine gönderim **kapalı** |
| Tetikleme | Yalnızca elle (Codemagic'te **Start new build**) |

Repoda gizli bilgi yok: API anahtarı, sertifika, profil ve Firebase değerleri Codemagic'te tutulur.

## 1. Apple Developer (developer.apple.com)

1. **Certificates, IDs & Profiles → Identifiers → +** → *App IDs* → *App*.
   - Bundle ID: **Explicit**, `com.alibarantc.smartclothes`.
   - Description: `SmartClothes`.
   - Ek capability gerekmez. Hatırlatmalar yerel bildirim olduğu için Push Notifications gerekmez.
2. Profil ve sertifikayı Codemagic'in oluşturmasını istiyorsan burada başka bir şey yapma (adım 3.3).

## 2. App Store Connect (appstoreconnect.apple.com)

1. **Uygulamalar → + → Yeni Uygulama**:
   - Platform: iOS.
   - Ad: **SmartClothes** (ad başka bir uygulamada kullanılıyorsa farklı bir ad seçmen gerekir).
   - Birincil dil: Türkçe.
   - Bundle ID: `com.alibarantc.smartclothes`.
   - SKU: örneğin `smartclothes-ios`.
2. Uygulama sayfasında **Uygulama Bilgileri → Apple Kimliği** altındaki sayısal değeri not al. Bu değer `APP_STORE_APPLE_ID` olacak.
3. **Kullanıcılar ve Erişim → Entegrasyonlar → App Store Connect API → Takım Anahtarları → +**:
   - Ad: `Codemagic`, Erişim: **App Manager**.
   - **Issuer ID**'yi, **Key ID**'yi not al ve `.p8` dosyasını indir. Dosya yalnızca bir kez indirilebilir; repoya koyma.

## 3. Codemagic (codemagic.io)

1. **Add application** → GitHub → `alibarantc/smartclothes` → proje türü *Flutter App (via codemagic.yaml)*.
2. **Team settings → Team integrations → Developer Portal → Manage keys → Add key**:
   - Key name: **`codemagic`**. Bu ad `codemagic.yaml` içindeki `app_store_connect: codemagic` ile aynı olmalı.
   - Issuer ID, Key ID ve `.p8` dosyasını gir.
3. **Team settings → Code signing identities**:
   - **iOS certificates → Generate certificate → Apple Distribution**. Codemagic sertifikayı API anahtarıyla oluşturur ve saklar. Elinde zaten bir `.p12` varsa onu şifresiyle yükleyebilirsin.
   - **iOS provisioning profiles → Fetch profiles**. `com.alibarantc.smartclothes` için bir *App Store* profili yoksa Apple Developer → Profiles → + → *App Store Connect* ile oluştur (bu sertifikayı seç), sonra tekrar *Fetch* yap.
4. **Uygulama → Environment variables**: `smartclothes_ios` adında bir grup oluştur:
   - `SMARTCLOTHES_IOS_CONFIG`: **Secure** işaretli. Değeri `firebase.env.json` dosyasının tüm içeriği (anahtarlar için `firebase.env.example.json`). `FIREBASE_IOS_BUNDLE_ID` mutlaka `com.alibarantc.smartclothes` olmalı.
   - `APP_STORE_APPLE_ID`: 2.2'deki sayısal Apple ID.
5. **Start new build** → branch'i seç → workflow **iOS release → TestFlight**.

Derleme şunları yapar:
1. Firebase değerlerini doğrular. Eksikse ya da bundle kimliği tutmuyorsa durur; demo-only bir uygulama yüklenmez.
2. `flutter analyze` ve `flutter test` çalıştırır.
3. İmzalama profillerini uygular, `pod install` yapar.
4. IPA'yı derleyip TestFlight'a yükler.

## 4. Firebase

1. Firebase Console → Proje ayarları → **iOS uygulaması ekle** → bundle kimliği `com.alibarantc.smartclothes`.
   - İnen `GoogleService-Info.plist` dosyasını projeye **ekleme**. Yalnızca değerlerini `SMARTCLOTHES_IOS_CONFIG`'a yaz (`docs/firebase-setup.md` §4).
2. **Authentication → Sign-in method → E-posta/Şifre** etkin olmalı.
3. Kuralları ve indeksleri dağıt (`docs/firebase-setup.md` §8). Canlı projeye dağıtım ayrı onay gerektirir.

## 5. TestFlight

- Yükleme bittiğinde derleme App Store Connect → TestFlight'ta "İşleniyor" görünür (10–30 dk).
- **Şifreleme beyanı:** `Info.plist` içinde `ITSAppUsesNonExemptEncryption = false`. Uygulama yalnızca işletim sisteminin standart HTTPS şifrelemesini kullanır; bu yüzden her derlemede soru sorulmaz. Uygulamaya kendi şifreleme kodun eklenirse bu değer gözden geçirilmeli.
- **Dahili test:** TestFlight → Dahili Test → grup oluştur → kendini ekle. İnceleme gerekmez.
- **Harici test:** Beta App Review gerekir. Test bilgileri ve demo hesap (veya "Demo Olarak Devam Et" açıklaması) istenir.

## 6. App Store Connect gizlilik bilgileri

**App Privacy** bölümünü `ios/Runner/PrivacyInfo.xcprivacy` ile tutarlı doldur:

- **İzleme (tracking):** Yok.
- **Kimliğine bağlı toplanan veriler** (amaç: uygulama işlevi):
  - E-posta adresi
  - Kullanıcı kimliği
  - Fotoğraflar
  - Diğer kullanıcı içeriği (kıyafet, kombin, giyim ve alışveriş kayıtları)
  - Diğer finansal bilgiler (kullanıcının girdiği bütçe ve harcamalar)
- **Kimliğe bağlı olmayan:** Yaklaşık konum. Hava durumu için Open-Meteo'ya yuvarlanmış koordinat gönderilir.

Bu yanıtlar uygulamanın bugünkü davranışına göredir. Uygulamaya analitik, reklam veya çökme raporlama eklenirse ikisi birlikte güncellenmeli. **Gizlilik politikası URL'si** de bu bölümde zorunlu; henüz yok.

## 7. Bu repodan doğrulanamayanlar

- Codemagic derlemesi bu ortamda çalıştırılamadı. YAML sözdizimi ve betikler yerelde kontrol edildi; asıl doğrulama ilk Codemagic derlemesi olacak.
- İmzalama, TestFlight yüklemesi ve gerçek iPhone'da çalıştırma hesap erişimi gerektirir.
