# Tasarım sistemi (Commit #20)

Kıyafet fotoğraflarını öne çıkaran sade bir arayüz: açık krem yüzeyler,
koyu kömür metin ve tek bir zeytin yeşili vurgu. Renkler fotoğraflarla
yarışmasın diye yüzeyler nötr tutuldu.

## Renkler (`lib/core/theme/app_colors.dart`)

| Rol | Açık tema | Koyu tema |
|---|---|---|
| Arka plan | `#F7F4EC` krem | `#151713` |
| Kart / yüzey | `#FFFDF8` | `#1E211B` |
| İkincil yüzey (kum) | `#EDE7D9` | `#2A2E25` |
| Metin | `#23251F` kömür | `#ECEAE2` |
| İkincil metin | `#5A5D52` | `#A9AC9F` |
| Vurgu (tek) | `#556B2F` zeytin yeşili | `#B9C78A` |
| Vurgu kabı | `#E4E9D2` | `#3A4426` |
| Kirli (rozet) | `#8A4B0F` / `#FBE8D0` | `#F2C48D` / `#3A2A17` |
| Temiz (rozet) | `#3E5A2A` / `#E3EBD3` | `#C9D7AE` / `#2A3220` |
| Hata | `#B3261E` | `#FFB4AB` |

Kontrast (WCAG 2.1 AA, en az 4,5:1) `test/core/theme_test.dart` içinde her
iki tema için ölçülür: metin/arka plan, ikincil metin, buton etiketi/vurgu,
vurgu metni, seçili çip, etiket, hata ve çamaşır rozetleri. Önceki vurgu
(`#829580`) beyaz metinle 3,2:1 idi; yeni zeytin yeşili 5,9:1'dir.

## Tema (`lib/core/theme/app_theme.dart`)

Açık ve koyu tema aynı fonksiyonla (`_build`) üretilir; bileşenler iki
temada aynı davranır. Ortaklaştırılanlar: AppBar (sola hizalı başlık),
Card (kenarlıklı, gölgesiz, 16 dp köşe), Elevated/Filled/Outlined/Text/Icon
butonları (en az 48 dp dokunma alanı, 12 dp köşe), FAB, Chip, Segmented
button, TabBar, ListTile, Switch, Snackbar (yüzen), Dialog, BottomSheet,
PopupMenu, Badge, Divider, giriş alanları ve NavigationBar.

Boşluk ve köşe ölçüleri `AppSpacing` / `AppRadius` (`app_constants.dart`)
ile devam eder. En küçük yazı stili 11 sp'ye çıkarıldı.

## Ortak bileşenler

| Bileşen | Dosya | Kullanım |
|---|---|---|
| `SmartEmptyState` | `core/widgets/state_views.dart` | Boş durum: simge, başlık, açıklama, isteğe bağlı eylem |
| `SmartErrorState` | aynı | Hata mesajı ve "Tekrar dene" |
| `SmartNotice` | aynı | Bilgi/uyarı şeridi (hava uyarıları vb.) |
| `SmartTag` | aynı | Buton olmayan küçük etiket (öneri gerekçeleri) |
| `LaundryStatusBadge` | `wardrobe/widgets/laundry_status_badge.dart` | Temiz/Kirli: renk + simge + metin; dokununca durum değişir (48 dp) |
| `GarmentPhoto` | `wardrobe/widgets/garment_photo.dart` | Yüklenirken, fotoğraf yokken, okunamadığında ve parça silinmişken aynı boyutta yer tutucu |

## Ekranlar

- **Ana Sayfa:** tarih ve "Bugün ne giysem?" başlığı; ardından
  **Günün Kombin Önerisi** (mevcut öneri motorunun temiz kıyafetler, stil
  profili ve geçerli hava verisiyle seçtiği ilk kombin, fotoğraflar,
  gerekçeler, "Tüm önerileri gör") ve Hava Durumu. Veri yoksa ne eksik
  olduğu söylenir; eski "Öneri Motoru Yakında" yer tutucusu kaldırıldı.
  Zil simgesi Bildirimler ekranını açar. Kullanım özeti, kaydedilenler ve
  Stil Kutusu kısa bölümler olarak devam eder.
- **Dolabım:** 84 dp fotoğraf, iki satıra kadar ad, kategori · renk ve
  Temiz/Kirli rozeti. Favoriler, Temiz, Kirli ve kategoriler tek yatay
  filtre satırında. Liste, "Kıyafet Ekle" butonunun altında kalmayacak
  kadar boşlukla biter.
- **Kombinler:** öneri kartında önce fotoğraflar, hemen altında
  "Bugün Giydim" (dolgulu buton), sonra parçalar ve "Neden bu kombin?"
  etiketleri. Kaydet ve Favori simgeleri kart başlığında. Filtreler tek
  satırda. Kaydedilenler/Favoriler sekmeleri aynı tema bileşenlerini
  kullanır.
- **Stil Kutusu ve Alışveriş:** kombin potansiyeli kendi simgesi ve vurgu
  rengiyle; istek listesindeki öneride "İstek listende" etiketi; detayda
  "Mağazalarda Ara" mağaza simgesiyle ve mağazanın kendi sitesinin
  açılacağını söyleyen açıklamayla. Hedef fiyat "Hedef fiyat" olarak,
  mağazaya geçiş "Mağazada Ara" + dış bağlantı simgesiyle ayrı kalır.
- **Profil, giriş, onboarding, kullanım geçmişi:** ortak tema ve
  bileşenleri otomatik alır; Bildirimler girişi korunur.

## Erişilebilirlik

`test/core/accessibility_layout_test.dart`:

- Ana Sayfa, Dolabım, Kombinler, Profil ve Bildirimler ekranı 320 dp
  genişlik (normal ve 1,5× yazı) ve 360 dp genişlik + 2× yazı ile, uzun
  Türkçe kıyafet adlarıyla, listelerin sonuna kadar kaydırılarak taşmasız.
- Koyu tema çizimi.
- Android dokunma alanı (48 dp), etiketli dokunma hedefi ve metin
  kontrastı kılavuzları (Dolabım, Ana Sayfa, Kombinler).
- Kirli durumu ekran okuyucuya "Çamaşır durumu: Kirli" olarak okunur.
- Klavye açıkken (280 dp) kıyafet düzenleyicide kaydet butonuna
  kaydırılabilir.

Bildirimden açılan hedefler korunur; açık bir düzenleyicide kaydedilmemiş
değişiklik varsa bildirim önce düzenleyicinin kendi çıkış onayını sorar
(`notification_unsaved_edits_test.dart`, `notification_routing_test.dart`).

## Ekran görüntüleri

`docs/screenshots/commit-20/` — önce/sonra, açık tema, 390×844 dp,
2× piksel oranı, örnek demo verisi ve sentetik kıyafet çizimleri. Test
çiziciyle üretildi (cihaz değil):

```
python3 tool/screenshots/make_garment_images.py /tmp/shots/garments
flutter test test/screenshots --dart-define=SHOT_DIR=/tmp/shots \
  --dart-define=SHOT_TAG=after
```
