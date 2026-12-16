# App Store Connect — mağaza bilgileri (Türkçe)

Bu metinleri App Store Connect → SmartClothes → **App Store** sekmesinde, Türkçe yerelleştirmeye kopyala. Karakter sınırları parantez içinde; her alan sınırın altında.

## Uygulama Bilgileri

| Alan | Değer |
|---|---|
| Ad (30) | `SmartClothes` (12) |
| Alt başlık (30) | `Dolabından akıllı kombinler` (27) |
| Birincil kategori | Yaşam Tarzı (Lifestyle) |
| İkincil kategori | Boş bırakılabilir |
| Gizlilik Politikası URL'si | `https://alibarantc.github.io/smartclothes/privacy.html` (site yayınlanınca; bkz. aşağı) |
| Destek URL'si | `https://alibarantc.github.io/smartclothes/` |
| Telif hakkı | `2026 Ali Baran Yılmaz` |

## Sürüm 1.0.0

**Tanıtım metni (170)**, 132 karakter. Sürüm göndermeden de değiştirilebilir:

> Dolabını fotoğraflarla oluştur, havaya ve tarzına uygun kombin önerileri al. Giydiklerini kaydet, unutulan parçaları yeniden keşfet.

**Anahtar kelimeler (100)**, 85 karakter. Virgülle ayrılır, uygulama adı tekrar edilmez:

```
kombin,dolap,gardırop,stil,moda,kıyafet,giyim,hava durumu,outfit,stil asistanı,günlük
```

**Açıklama (4000):**

```
SmartClothes, dolabındaki kıyafetlerden sana her gün uygun kombinler öneren kişisel stil asistanın.

DOLABINI OLUŞTUR
Kıyafetlerini fotoğrafıyla ekle; kategori, renk, mevsim ve kullanım alanına göre düzenle. Hangi parçanın temiz, hangisinin kirli olduğunu takip et, kirli kıyafetler önerilere girmesin.

SANA ÖZEL KOMBİNLER
Tarzını ve bütçeni seç, beğendiğin görünümleri işaretle. SmartClothes temiz kıyafetlerinden üst, alt ve ayakkabı uyumuna, tarzına, havaya ve son zamanlarda ne giydiğine göre sıralanmış kombinler önerir. Beğendiklerini kaydet, favorilerine ekle ya da kendi kombinini oluştur.

HAVAYA GÖRE GİYİN
Konum izni verirsen ya da şehrini seçersen öneriler o günün sıcaklığına, yağmura ve rüzgâra göre sıralanır; soğuk havada katman önerilir. Konumun yalnızca uygulama açıkken ve yaklaşık olarak kullanılır.

BUGÜN GİYDİM
Giydiğin kombini tek dokunuşla kaydet, yanlışlıkla kaydettiysen hemen geri al. Kullanım geçmişini liste ve takvim olarak gör; en çok ve en az giydiğin parçaları, uzun süredir dolapta bekleyenleri keşfet.

STİL KUTUSU VE ALIŞVERİŞ
Dolabındaki eksik parçaları ve hangi parçanın kaç yeni kombin açacağını gör. Alışveriş listeni ve aylık bütçeni tut, istersen mağazaların kendi arama sayfalarına git. SmartClothes ürün satmaz, reklam göstermez.

HATIRLATMALAR
İstersen günlük kombin, çamaşır ve uzun süredir giyilmeyen parçalar için hatırlatma al. Tüm hatırlatmalar varsayılan olarak kapalıdır.

GİZLİLİK
Reklam ve izleme yok. Hesap açmadan demo modunda deneyebilirsin; demo verileri telefonundan çıkmaz. Hesabınla kullandığında verilerin yalnızca sana açık şekilde saklanır ve hesabını uygulamanın içinden istediğin an silebilirsin.

Hava verisi: Open-Meteo.com (CC BY 4.0)
```

**Bu sürümdeki yenilikler:** İlk sürümde gerekmez; istenirse "SmartClothes'un ilk sürümü." yazılabilir.

## Yaş derecelendirmesi

Anketteki içerik sorularının hepsi **"Yok/Hayır"**: şiddet, cinsellik, kumar ve diğerleri. Diğer yanıtlar:

- Kullanıcı tarafından oluşturulan içerik: kullanıcının kendi fotoğrafları yalnızca kendisine görünür, başkalarıyla paylaşılmaz; kullanıcılar arası paylaşım veya mesajlaşma yok.
- Sınırsız web erişimi: **Hayır**. Mağaza bağlantıları uygulama içinde değil, cihazın tarayıcısında açılır.

Beklenen sonuç en düşük derecedir. Apple'ın sonuç ekranında kontrol et.

## App Privacy (Uygulama Gizliliği)

Yanıtlar `docs/codemagic-ios.md` §6 ve `ios/Runner/PrivacyInfo.xcprivacy` ile aynı olmalı.

## App Review bilgileri

- **Giriş bilgisi gerekli:** Evet. Firebase'de inceleme için ayrı bir **test hesabı** oluştur (gerçek kişisel veri içermeyen). E-posta ve şifresini yalnızca App Store Connect'teki *App Review Information* alanına yaz; repoya veya bu dosyaya yazma.
- **Notlar** (kopyalanabilir):

```
SmartClothes'u hesap açmadan denemek için açılış ekranında "Demo Olarak Devam Et"e dokunun. Demo verileri yalnızca cihazda saklanır.

Bulut hesabı özelliklerini ve hesap silmeyi denemek için verdiğimiz test hesabıyla giriş yapın. Hesap silme: Profil sekmesi → "Hesabı Sil" → şifre ve onay → "Hesabımı Kalıcı Olarak Sil".

Konum izni isteğe bağlıdır ve yalnızca hava durumu için, uygulama açıkken kullanılır; izin verilmezse şehir seçilebilir. Uygulama kamerayı kullanmaz, fotoğraflar galeriden seçilir. Mağaza bağlantıları yalnızca mağazaların arama sayfalarını Safari'de açar; uygulama içi satın alma yoktur.
```

## Ekran görüntüleri

Apple, yalnızca iPhone'da çalışan bir uygulama için en az bir **orta boy Dynamic Island iPhone** ekran görüntüsü istiyor. Ayrıca büyük ekran seti (6,9 inç) ya da onun yerine 6,5 inç seti gerekiyor. Her iki set hazır, demo verisiyle ve aynı sırayla:

| Klasör | Boyut | App Store Connect'teki yeri |
|---|---|---|
| `docs/app-store-screenshots/iphone-medium-1206x2622/` | 1206 × 2622 | iPhone — Dynamic Island (orta ekran) |
| `docs/app-store-screenshots/iphone-large-1320x2868/` | 1320 × 2868 | iPhone — Dynamic Island (büyük ekran, 6,9 inç) |

Sıra: 1 Ana Sayfa, 2 Dolabım, 3 Kombinler, 4 Stil Kutusu. Görüntüler RGB PNG, saydamlık yok.

Yeniden üretmek için `test/screenshots/screenshot_capture_test.dart` başındaki komutlara bak. iPad desteklenmediği için iPad görüntüsü gerekmez.

## Web sayfaları (gizlilik, hesap silme, destek)

Sayfalar `site/` klasöründe. Yayınlamadan önce:

1. Geliştirici adı ve iletişim e-postası sayfalara işlendi (Ali Baran Yılmaz, alibaran71s@gmail.com). Yayın iş akışı, doldurulmamış yer tutucu kalırsa durur.
2. Gizlilik politikası metnini kendin de oku. Bu metin uygulamanın bugünkü davranışına göre yazıldı, ama hukuki danışmanlık yerine geçmez; özellikle KVKK kapsamındaki yurt dışına veri aktarımı konusunu bir uzmana sordurmak iyi olur.
3. GitHub'da **Settings → Pages → Source: GitHub Actions** seç, sonra **Actions → Publish site → Run workflow**.

Sayfalar `https://alibarantc.github.io/smartclothes/` adresinde yayınlanır. Google Play'in istediği web silme bağlantısı: `.../delete-account.html`.
