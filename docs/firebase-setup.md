# SmartClothes — Firebase Kurulum Kılavuzu

> [!IMPORTANT]
> SmartClothes uygulaması Firebase yapılandırması **olmadan da eksiksiz çalışır**. Ana ekran, dolap, kombinler ve profil ekranları demo/çevrimdışı modda sorunsuz açılır. Bulut özellikleri (kullanıcı hesabı, gardırop senkronizasyonu, fotoğraf yükleme) aktif edilmek istendiğinde bu kılavuzdaki adımlar takip edilmelidir.

---

## İçindekiler

1. [Firebase Projesi Oluşturma](#1-firebase-projesi-oluşturma)
2. [Android ve iOS Uygulamalarını Kaydetme](#2-android-ve-ios-uygulamalarını-kaydetme)
3. [FlutterFire CLI Kurulumu](#3-flutterfire-cli-kurulumu)
4. [flutterfire configure İşlemi](#4-flutterfire-configure-işlemi)
5. [Firebase Authentication Kurulumu](#5-firebase-authentication-kurulumu)
6. [Cloud Firestore Kurulumu](#6-cloud-firestore-kurulumu)
7. [Firebase Storage Kurulumu ve Faturalandırma](#7-firebase-storage-kurulumu-ve-faturalandırma)
8. [Güvenlik Kurallarını Dağıtma (Deploy)](#8-güvenlik-kurallarını-dağıtma-deploy)
9. [Yerel Geliştirme (Local Development)](#9-yerel-geliştirme-local-development)
10. [GitHub Actions ve CI Yapılandırması](#10-github-actions-ve-ci-yapılandırması)
11. [Firebase Bağlantısını Doğrulama](#11-firebase-bağlantısını-doğrulama)

---

## 1. Firebase Projesi Oluşturma

1. Tarayıcınızda [https://console.firebase.google.com](https://console.firebase.google.com) adresini açın ve Google hesabınızla giriş yapın.
2. **Proje Ekle** (Add project) butonuna tıklayın.
3. Proje adını girin (Örn: `smartclothes-app` veya `smartclothes-dev`).
4. Google Analytics adımını isteğe bağlı olarak etkinleştirin veya şimdilik kapatın.
5. **Proje Oluştur** butonuna tıklayın ve Firebase'in ortamı hazırlamasını bekleyin.

---

## 2. Android ve iOS Uygulamalarını Kaydetme

SmartClothes'un iOS bundle kimliği `com.alibarantc.smartclothes`, Android paket adı ise şimdilik `com.example.smartclothes`.

> [!WARNING]
> Google Play `com.example` ile başlayan paket adlarını kabul etmez; Android paket adı Play'e yüklemeden önce değiştirilmeli. Yayından önce kalıcı kimlik seçilip uygulamada değiştirilmeli ve Firebase uygulamaları o kimlikle kaydedilmelidir (bkz. `docs/mvp-release-checklist.md`). Kimlik mağazada yayımlandıktan sonra değiştirilemez.

### Android Yapılandırması
1. Firebase Console ana sayfasında **Android simgesine** tıklayın.
2. **Android paket adı**: `com.example.smartclothes` girin.
3. Uygulama takma adı (isteğe bağlı): `SmartClothes Android`.
4. `google-services.json` yapılandırma dosyasını indirin.
5. Dosyayı projenin `android/app/google-services.json` konumuna yerleştirin.

> [!CAUTION]
> `google-services.json` dosyası hassas API anahtarları içerir. Bu dosya `.gitignore` listesindedir; **kesinlikle GitHub'a commit etmeyin**.

### iOS Yapılandırması
1. Firebase Console'da **Uygulama Ekle → iOS** seçin.
2. **iOS bundle kimliği**: `com.alibarantc.smartclothes` girin.
3. `GoogleService-Info.plist` yapılandırma dosyasını indirin.
4. Dosyayı projenin `ios/Runner/GoogleService-Info.plist` konumuna yerleştirin.

> [!CAUTION]
> `GoogleService-Info.plist` dosyası `.gitignore` listesindedir; **kesinlikle GitHub'a commit etmeyin**.

---

## 3. FlutterFire CLI Kurulumu

FlutterFire CLI, Firebase yapılandırmasını otomatik olarak yönetir.

1. **Firebase CLI Kurulumu:**
   Node.js kurulu ise terminalden çalıştırın:
   ```bash
   npm install -g firebase-tools
   firebase login
   ```

2. **FlutterFire CLI Kurulumu:**
   ```bash
   dart pub global activate flutterfire_cli
   ```

3. **PATH Ayarı (Gerekirse):**
   - Windows PowerShell:
     ```powershell
     $env:PATH += ";$env:USERPROFILE\AppData\Local\Pub\Cache\bin"
     ```
   - macOS / Linux:
     ```bash
     export PATH="$PATH:$HOME/.pub-cache/bin"
     ```

---

## 4. Firebase Değerlerini Derlemeye Verme

Uygulama Firebase proje değerlerini **derleme zamanında** alır; repoda hiçbir proje değeri tutulmaz (`lib/core/config/firebase_config.dart`). `flutterfire configure` tarafından üretilen `lib/firebase_options.dart` kullanılmaz.

1. `firebase.env.example.json` dosyasını `firebase.env.json` adıyla kopyalayın. Bu dosya `.gitignore` listesindedir, commit etmeyin.
2. Değerleri Firebase Console → Proje ayarları → Uygulamalarınız bölümünden doldurun:

| Anahtar | Nereden |
|---|---|
| `FIREBASE_PROJECT_ID` | Proje kimliği |
| `FIREBASE_MESSAGING_SENDER_ID` | Proje numarası |
| `FIREBASE_STORAGE_BUCKET` | Storage paketi (ör. `<proje>.firebasestorage.app`) |
| `FIREBASE_ANDROID_API_KEY` / `FIREBASE_ANDROID_APP_ID` | Android uygulaması (`google-services.json` içindeki `current_key` ve `mobilesdk_app_id`) |
| `FIREBASE_IOS_API_KEY` / `FIREBASE_IOS_APP_ID` / `FIREBASE_IOS_BUNDLE_ID` | iOS uygulaması (`GoogleService-Info.plist` içindeki `API_KEY`, `GOOGLE_APP_ID`, `BUNDLE_ID`) |

3. Çalıştırma ve derleme komutlarına dosyayı ekleyin:

```bash
flutter run --dart-define-from-file=firebase.env.json
flutter build appbundle --release --dart-define-from-file=firebase.env.json
flutter build ipa --release --dart-define-from-file=firebase.env.json
```

### iOS notu: `GoogleService-Info.plist`

Bu projede iOS için `GoogleService-Info.plist` dosyası **kullanılmaz ve repoda yoktur**. Firebase, Dart tarafında `Firebase.initializeApp(options: ...)` ile yukarıdaki derleme değerlerinden başlatılır; Auth (e-posta/şifre), Firestore ve Storage bu yolla iOS'ta çalışır, ek URL şeması veya Keychain ayarı gerekmez.

Yapman gereken: Firebase Console'da iOS uygulamasını **`com.alibarantc.smartclothes`** bundle kimliğiyle kaydet, indirilen `GoogleService-Info.plist` içindeki `API_KEY`, `GOOGLE_APP_ID`, `BUNDLE_ID` değerlerini `FIREBASE_IOS_*` anahtarlarına yaz. Plist dosyasını repoya ekleme. Codemagic'te bu değerler `FIREBASE_ENV_JSON` gizli değişkeniyle verilir (bkz. `docs/codemagic-ios.md`).

Bir platformun anahtarlarından biri bile eksikse Firebase hiç başlatılmaz: uygulama demo modunda açılır, giriş ve kayıt ekranları "bulut hesapları bu sürümde yapılandırılmamış" kartını gösterir. Konsola yalnızca eksik anahtarların **adları** yazılır.

---

## 5. Firebase Authentication Kurulumu

SmartClothes kullanıcı hesapları, e-posta ve şifre kimlik doğrulaması üzerinden çalışır.

1. Firebase Console sol menüsünden **Build → Authentication** bölümüne gidin.
2. İlk kez açıyorsanız **Başlayın** (Get started) butonuna tıklayın.
3. **Sign-in method** (Oturum açma yöntemi) sekmesine geçin.
4. Sağlayıcılar listesinden **Email/Password** (E-posta/Şifre) seçeneğine tıklayın.
5. İlk anahtar olan **Email/Password** seçeneğini etkinleştirin (Enable).
6. "Email link (passwordless sign-in)" seçeneğini kapalı bırakın.
7. **Kaydet** (Save) butonuna basarak ayarı uygulayın.

Bu adım tamamlandıktan sonra, `AuthService` sınıfı üzerinden e-posta/şifre ile kayıt, giriş ve şifre sıfırlama işlemleri otomatik olarak aktif hale gelir.

---

## 6. Cloud Firestore Kurulumu

1. Firebase Console sol menüsünden **Build → Firestore Database** bölümüne gidin.
2. **Veritabanı Oluştur** (Create database) butonuna tıklayın.
3. **Üretim Modunda Başlat** (Start in production mode) seçeneğini seçin (Varsayılan olarak tüm erişimleri engeller).
4. Veritabanı konumunu seçin (Örn: Türkiye için `europe-west3` Frankfurt veya `europe-west1` Belçika).
5. **Etkinleştir** butonuna tıklayın.

---

## 7. Firebase Storage Kurulumu ve Faturalandırma

Kıyafet fotoğraflarının saklanması için Cloud Storage kullanılır.

1. Firebase Console sol menüsünden **Build → Storage** bölümüne gidin.
2. **Başlayın** (Get started) butonuna tıklayın.
3. **Üretim Modu** seçin ve Firestore ile aynı bölgeyi belirleyin.
4. Kurulumu tamamlayın.

> [!WARNING]
> Firebase Storage kullanımı için projenin **Blaze (Kullandıkça Öde)** planında olması gerekebilir. Geliştirme aşamasındaki düşük boyutlu test kullanımları için fatura limitleri (ücretsiz kota) mevcuttur; beklenmeyen harcamaları önlemek için Google Cloud Console üzerinden bütçe uyarıları ayarlayabilirsiniz.

---

## 8. Güvenlik Kurallarını ve İndeksleri Dağıtma (Deploy)

| Dosya | Açıklama |
|---|---|
| `firestore.rules` | Firestore güvenlik kuralları (yalnızca hesap sahibi kendi `users/{uid}` verisine erişir) |
| `firestore.indexes.json` | Kaydedilen kombinler, kullanım geçmişi vb. sorgularının bileşik indeksleri |
| `storage.rules` | Kıyafet fotoğrafları: yalnızca sahibi, en çok 8 MiB, jpeg/png/webp |
| `firebase.json` | Firebase CLI yapılandırması |

Dağıtmadan önce kural testlerini emülatörde çalıştırın (`cd firestore-tests && npm ci && npm test`), ardından:

```bash
firebase deploy --only firestore:rules,firestore:indexes,storage --project <proje-kimliği>
```

İndekslerin oluşması birkaç dakika sürebilir (Firebase Console → Firestore → İndeksler). Geri dönüş için önceki sürümün etiketindeki dosyaları yeniden dağıtın; ayrıntılar `docs/mvp-release-checklist.md` içinde.

---

## 9. Yerel Geliştirme (Local Development)

- **Firebase Olmadan Çalışma:**
  Firebase henüz yapılandırılmamışsa, `FirebaseService.initialize()` fonksiyonu hata fırlatmaz. Konsola şu uyarıyı yazarak uygulamayı demo modunda başlatır:
  ```text
  ⚠️ [SmartClothes] Firebase yapılandırması mevcut değil — Firebase başlatma işlemi kontrollü şekilde atlandı.
  ```
- **Firebase Bağlantısı Yapıldığında:**
  `flutterfire configure` çalıştırıldıktan sonra uygulama açılışında konsolda şu mesaj görülür:
  ```text
  ✅ [SmartClothes] Firebase başarıyla başlatıldı.
  ```

---

## 10. GitHub Actions ve CI Yapılandırması

SmartClothes sürekli entegrasyon (CI) boru hattı (`.github/workflows/ci.yml`):
- `flutter analyze --fatal-infos`
- `flutter test`
- `flutter build apk --debug`
- `flutter build ios --release --no-codesign`

adımlarını çalıştırır.

CI ortamında gerçek bir Firebase projesi veya kimlik bilgisi **gerekmez**. Uygulama mimarisi eksik yapılandırmayı kontrollü şekilde atladığı için testler ve derlemeler Firebase bağımlılığı olmadan başarıyla tamamlanır. Gizli anahtarlar asla Git reposuna eklenmez.

---

## 11. Firebase Bağlantısını Doğrulama

Firebase kurulumunu doğrulamak için:

1. Uygulamayı emülatörde veya gerçek cihazda başlatın:
   ```bash
   flutter run
   ```
2. Hata ayıklama (debug) konsolunda:
   ```text
   ✅ [SmartClothes] Firebase başarıyla başlatıldı.
   ```
   ifadesinin yer aldığını kontrol edin.
3. `FirebaseService.isInitialized` değerinin `true` döndüğünü teyit edin.
