# Bildirimler (Commit #19)

Üç yerel hatırlatma vardır. Hepsi **başlangıçta kapalıdır**, cihazda ve
hesap bazında saklanır (`smartclothes.notifications.v1.<hesap>`; demo modu
`demo` anahtarıyla ayrıdır). Sunucu tarafı (push) bildirim yoktur.

| Hatırlatma | Zamanlama | Dokununca |
|---|---|---|
| Günlük kombin | Her gün seçilen saatte (OS tekrarlar) | Kombinler sekmesi |
| Çamaşır | Seçilen gün ve saatte, **tek seferlik**; yalnızca kirli parça varsa | Dolabım, "Kirli" filtresi |
| Uzun süredir kullanılmayan parçalar | Seçilen gün ve saatte, **tek seferlik**; yalnızca yeterli geçmiş ve 30 gündür giyilmeyen parça varsa | Dolabım |

Profil → Uygulama Ayarları → **Bildirimler** ekranından açılır.

## Mimari

```
lib/features/notifications/
  models/       reminder_kind.dart (kararlı kimlikler 1901/1902/1903, kanal, metin)
                notification_settings.dart (ayarlar, saat, gün)
  services/     notification_scheduler.dart (soyut arayüz, testlerde sahte)
                plugin_notification_scheduler.dart (flutter_local_notifications + başlatma)
                reminder_planner.dart (sonraki yerel saat, payload)
                reminder_data_source.dart (kirli sayısı, kullanılmayan parça kontrolü)
                notification_router.dart (dokunulan bildirimi bekletir, hesabı doğrular)
  controllers/  notification_controller.dart (planlama, oturum, izin)
  presentation/ notification_settings_screen.dart, notification_session.dart
```

## Paket seçimi

- `flutter_local_notifications 17.2.4`, `timezone ^0.9.4`,
  `flutter_timezone 3.0.1`, `app_settings ^6.1.1`.
- Proje Flutter 3.24 / Dart 3.5 ve AGP 8.1 kullanıyor. Eklentinin 19.x
  sürümü Dart açısından uyumlu, ancak belgesi AGP 8.6+ ve desugar 2.x
  istiyor; Android derleme altyapısını yükseltmemek için bu araçlarla
  çıkmış 17.2.4 seçildi (AGP 7.3.1+, `compileSdk 34`). Kurulum bu
  sürümün README'sine göre yapıldı.

## Platform kurulumu

**Android**
- `POST_NOTIFICATIONS` (Android 13+ çalışma zamanı izni) ve
  `RECEIVE_BOOT_COMPLETED` (yeniden başlatma sonrası planları geri yükleme).
- `ScheduledNotificationReceiver` ve `ScheduledNotificationBootReceiver`
  `AndroidManifest.xml` içinde.
- `coreLibraryDesugaringEnabled true` + `desugar_jdk_libs 1.2.2`.
- **Hassas alarm izni yok.** Planlar `AndroidScheduleMode.inexactAllowWhileIdle`
  ile verilir; `SCHEDULE_EXACT_ALARM`/`USE_EXACT_ALARM` istenmez. Bu yüzden
  teslimat saati işletim sistemine bağlıdır: Doze ve pil tasarrufu bildirimi
  birkaç dakika (bazı üretici arayüzlerinde daha fazla) geciktirebilir.
  Uygulamayı "Zorla durdur" yapmak bazı cihazlarda planları siler; uygulama
  tekrar açıldığında yeniden planlanır.
- Kanallar: `daily_outfit`, `laundry`, `unused_garments` (kullanıcı sistem
  ayarlarından ayrı ayrı kapatabilir).

**iOS**
- `AppDelegate.swift` içinde `UNUserNotificationCenter` delegesi atanır
  (dokunma ve ön planda gösterim).
- Başlangıçta izin **istenmez** (`requestAlertPermission: false` vb.); izin
  kullanıcı bir hatırlatmayı açtığında istenir.
- iOS en fazla 64 bekleyen yerel bildirim tutar; uygulama en fazla 3 kullanır.

## İzin akışı

1. Kullanıcı bir hatırlatmayı açar → ayar kaydedilir → izin yoksa OS izni
   istenir.
2. Reddedilirse ayar açık kalır ama hiçbir şey planlanmaz; ekranda
   "Bildirim izni kapalı" kartı ve **Ayarları aç** kısayolu
   (`app_settings`, uygulamanın bildirim ayarları) görünür.
3. Uygulama ön plana döndüğünde (ör. sistem ayarlarından) izin yeniden
   okunur; izin verilmişse hatırlatmalar otomatik planlanır, geri
   alınmışsa bekleyenler iptal edilir.
4. Android 13+ iki kez reddedilen izin için istem bir daha görünmez; bu
   durumda yalnızca ayarlar kısayolu işe yarar. Android 12 ve öncesinde
   bildirimler varsayılan açıktır, yalnızca sistemden engellenebilir.

## Zamanlama kuralları

- Saatler **cihazın yerel saat dilimine** göre hesaplanır
  (`flutter_timezone` ile IANA adı, `timezone` ile `TZDateTime`). Duvar saati
  korunur: yaz saati geçişinden sonra da 08:00 08:00 kalır. Bilinmeyen bir
  saat dilimi adı UTC'ye düşer.
- Her türün **kararlı kimliği** vardır; aynı ayarı tekrar kaydetmek aynı
  isteği değiştirir, ikinci bir bildirim oluşmaz.
- Saat/gün değişince plan aynı kimlikle yenilenir; bir tür kapatılınca
  yalnızca o kimlik iptal edilir.
- Günlük kombin OS tarafından her gün tekrarlanır (`DateTimeComponents.time`).
  İçeriği genel olduğu için veri gerektirmez.
- Çamaşır ve kullanılmayan parça hatırlatmaları **tek seferliktir**:
  uygulama kapalıyken kirli parçalar veya kullanım geçmişi yeniden
  sorgulanamaz, bu yüzden süresiz tekrarlanmazlar. Planlanan an geçtikten
  sonra uygulama açılana kadar yeni bir hatırlatma gelmez.

### Yeniden planlama hangi olaylarda olur?

- Uygulama açıldığında oturum belli olunca,
- uygulama ön plana döndüğünde (izin, saat dilimi ve veri yeniden okunur),
- bildirim ayarı değiştiğinde,
- dolapta bir değişiklikten sonra (kirli/temiz değişimi, düzenleme, silme)
  ve "Bugün Giydim" kıyafetleri kirliye çevirdiğinde (400 ms gecikmeyle,
  yalnızca çamaşır veya kullanılmayan parça hatırlatması açıksa),
- oturum değiştiğinde.

Ekrandaki durum satırı bilinen son durumu gösterir: sonraki zaman, kaç
kirli/kullanılmayan parça bulunduğu ya da neden planlanmadığı ("Kirli parça
yok", "Kullanım geçmişin 30 günden kısa", "Bildirim izni kapalı", "Veri
okunamadı").

### Doğrulanmış veri

- **Çamaşır:** hesabın gardırobunda `laundryStatus == dirty` olan parça
  sayısı (#5). Okunamazsa planlanmaz ve bekleyen iptal edilir. 0 ise bekleyen
  iptal edilir.
- **Kullanılmayan parçalar:** #16 kullanım geçmişi. Son 30 günün kayıtları,
  toplam kayıt sayısı ve gardırop okunur.
  - Geçmiş okunamazsa → planlanmaz.
  - Hiç kayıt yoksa veya tüm kayıtlar son 30 güne aitse (geçmiş 30 günden
    kısa) → **yetersiz**, planlanmaz. Aksi hâlde yeni başlanan takip her
    parçayı "giyilmemiş" gösterirdi.
  - En az 30 gündür dolapta olan ve son 30 günde giyilmeyen parçalar sayılır.

## Oturum ve hesap değişimi

- `AuthGate` her dalı `NotificationSession` ile sarar ve etkin hesabı
  bildirir (`demo`, UID veya çıkışta `null`).
- Hesap farklıysa önce tüm bekleyen hatırlatmalar iptal edilir (uygulamanın
  önceki çalışmasından kalanlar dahil; son hesap cihazda tutulur), sonra
  yeni hesabın ayarları yüklenip planlanır.
- Her planlama bir nesil numarası taşır; arada oturum değişirse eski işlem
  hiçbir şey planlamadan biter.

## Bildirimden yönlendirme

- Payload yalnızca sürüm, tür kimliği ve hesabın kısa bir özetini (FNV-1a)
  içerir; UID, e-posta, konum veya kıyafet adı içermez.
- Uygulama kapalıyken: `getNotificationAppLaunchDetails` başlangıçta okunur.
  Arka planda/açıkken: `onDidReceiveNotificationResponse`.
- Dokunma `NotificationRouter`'da bekletilir; ana navigasyon oturum hazır
  olduğunda onu alır ve ilgili sekmeye geçer. Hesap özeti uyuşmazsa veya
  30 dakikadan uzun beklediyse hiçbir şey sorulmadan yok sayılır.
- Sekmelerin üstünde açık sayfalar varsa önce kaydedilmemiş girdisi olan
  düzenleyiciler (`UnsavedChangesGuard`: kıyafet düzenleyici ve kombin
  oluşturma) kendi "Değişiklikler kaydedilmedi" onayını gösterir:
  - **Düzenlemeye dön:** düzenleyici ve tüm girilen değerler kalır,
    bildirim hedefi bırakılır.
  - **Çık:** açık sayfalar kapanır, bildirimin ekranı açılır.
  - Değişiklik yoksa onay sorulmadan sayfalar kapanıp hedef açılır.
  - Onay açıkken gelen yeni dokunmalar ikinci bir pencere açmaz; çıkışta
    en son dokunulan bildirimin hedefi açılır.
- Testler: `test/features/notifications/notification_unsaved_edits_test.dart`.

## Bildirim içeriği ve hava durumu

- Metinler geneldir ("Bugünkü kombin önerine göz at."); kilit ekranında
  konum, kıyafet adı veya hesap bilgisi yoktur. Android'de görünürlük
  `private`'tır.
- Bildirim gelecekte hava durumu kontrol etmez. Kullanıcı dokunduğunda
  Kombinler ekranı mevcut motorla temiz kıyafetleri, stil profilini ve o
  anki hava durumunu değerlendirir. Bildirimde hava durumu uyarısı yoktur.

## Testler

`test/features/notifications/notification_test.dart` (sahte zamanlayıcı ve
veri kaynağı): sonraki saat hesapları, yıl sonu, yaz saati (Berlin ilkbahar/
sonbahar ve atlanan saat), saat dilimi değişimi, ayar saklama, payload
gizliliği, varsayılan kapalı, izin reddi ve sonradan açılması, izin geri
alınması, mükerrer kayıt, saat değişikliği, tek türü kapatma, kirli parçalar
temizlenince iptal, okunamayan veri, yetersiz/yeterli geçmiş, hesap değişimi
ve çıkış, önceki çalışmadan kalan planlar, eski asenkron işlem, ayarlar
ekranı ve bildirimden yönlendirme (Kombinler, kirli filtresi, başka hesap).

## Cihazda manuel test adımları

Bu senaryolar **gerçek cihazda henüz denenmedi**; birim/widget testleri
yalnızca sahte zamanlayıcıyla çalışır.

**Android (13+ cihaz veya emülatör)**
1. Profil → Bildirimler: üç anahtar kapalı. Günlük kombini aç → sistem izin
   istemi gelir → İzin ver. Saati 2–3 dakika sonrasına al.
2. Uygulamayı arka plana al; bildirim birkaç dakika içinde gelmeli
   (inexact). Dokun → Kombinler açılmalı.
3. Uygulamayı tamamen kapat (son uygulamalardan kaydır); ertesi tetik için
   saati yine yakın bir zamana al, bildirime dokun → uygulama açılıp
   Kombinler'e gitmeli.
4. Bir parçayı kirli yap, çamaşır hatırlatmasını bugünün gününe ve yakın
   saate ayarla → bildirim → dokun → Dolabım "Kirli" filtresiyle açılmalı.
   Tüm parçaları temizle → ayar ekranında "Kirli parça yok", bildirim gelmemeli.
5. İzni reddet (veya ayarlardan kapat) → "Bildirim izni kapalı" kartı →
   Ayarları aç → izni aç → uygulamaya dön → durum "Sonraki: …" olmalı.
6. Cihazı yeniden başlat → günlük bildirim yine gelmeli (BOOT_COMPLETED).
7. Saat dilimini değiştir (ör. İstanbul → Berlin) → uygulamayı aç → saat
   yerel olarak aynı kalmalı.
8. Çıkış yap → bekleyen bildirim gelmemeli; başka hesapla gir → önceki
   hesabın ayarları görünmemeli.
9. Android 12 veya altı: izin istemi yoktur; sistemden bildirimleri engelle
   ve 5. adımı tekrarla.

**iOS (gerçek cihaz; simülatör bildirim gösterir ama izin/kilit ekranı
davranışı farklı olabilir)**
1. İlk açılışta izin istenmemeli. Günlük kombini açınca izin istemi gelmeli.
2. Kilit ekranında yalnızca genel metin görünmeli.
3. Uygulama açıkken gelen bildirim banner olarak gösterilmeli; dokununca
   Kombinler açılmalı.
4. Ayarlar → SmartClothes → Bildirimler'den kapat, uygulamaya dön →
   uyarı kartı görünmeli; tekrar aç → plan yenilenmeli.
5. Uygulama kapalıyken dokunma → doğru ekran.

## Sınırlamalar

- Android teslimatı tam dakikasında değildir (hassas alarm izni bilinçli
  olarak istenmedi).
- Çamaşır ve kullanılmayan parça hatırlatmaları uygulama açılmadıkça
  yenilenmez (en fazla bir kez gelir).
- Bildirimde hava durumu veya kişiselleştirilmiş içerik yoktur.
- Uzak (push) bildirim, sessiz saatler veya bildirim geçmişi yoktur.
