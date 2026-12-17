# Değişiklik Günlüğü

Bu dosyadaki sürüm numaraları `pubspec.yaml` ile aynıdır (`sürüm+derleme`).

## [1.0.0] — App Store ilk sürüm hazırlığı — yayımlanmadı

0.1.0 yayın adayının içeriğiyle aynı; App Store'a çıkış için sürüm 1.0.0 (derleme 1) yapıldı.

- iOS bundle kimliği `com.alibarantc.smartclothes`. Android paket adı değişmedi.
- iOS izin metinleri gerçek kullanıma göre düzenlendi.
- App Store ikonu ve gizlilik bildirimi (privacy manifest) mağaza kurallarına uygun hale getirildi.
- Uygulama iPhone için dikey yönde çalışıyor.
- Codemagic ile iOS release derlemesi ve TestFlight yüklemesi eklendi (`codemagic.yaml`, `docs/codemagic-ios.md`).
- **Uygulama içinden hesap silme** (Profil → Hesabı Sil): şifreyle onay; kıyafetler, fotoğraflar, kombinler, kullanım geçmişi, Stil Kutusu ve alışveriş verileri, bu cihazdaki tercihler ve hesap kalıcı olarak silinir. İnternet yoksa hiçbir şey silinmez.
- Profildeki sürüm bilgisi 1.0.0 olarak güncellendi.
- **Marka ikonu:** Zeytin yeşili geometrik "S". iOS, Android (uyarlanabilir ve temalı ikon) ve web sayfalarında kullanılıyor. Bildirimlerde artık uygulama ikonu yerine Android'in istediği beyaz siluet gösteriliyor. İkonlar `tool/icon/make_app_icon.py` ile üretiliyor.
- Android uygulama kimliği `com.alibarantc.smartclothes` oldu (iOS ile aynı).
- **"Bu parçayı bul" altyapısı:** Stil Kutusu önerisinde mağazalardaki ürünler (en fazla 5 farklı marka; fotoğraf, fiyat, mağaza). Karta dokununca ürün sayfası açılır. Ürünler Firestore `productOffers` koleksiyonundan okunur; veri girilene kadar bölüm görünmez (`docs/product-offers.md`).

## [0.1.0] — MVP yayın adayı (beta) — yayımlanmadı

İlk beta sürümü. Bu sürüm henüz TestFlight'a veya Google Play'e yüklenmedi. Yayın engelleri ve doğrulama durumu için bkz. [docs/mvp-release-checklist.md](docs/mvp-release-checklist.md).

### Beta notları (testçilere)

SmartClothes, dolabındaki kıyafetlerden sana kombin öneren kişisel stil asistanıdır. Bu beta sürümünde şunları deneyebilirsin:

- **Hesap veya demo:** E-posta ile hesap açabilir ya da hesap açmadan demo modunda deneyebilirsin. Demo verileri yalnızca telefonunda kalır.
- **Stil profili:** İlk açılışta tarzını ve bütçeni seçer, katalogdan beğendiğin en az beş görünümü işaretlersin.
- **Dolabım:** Fotoğraflı kıyafet ekleyebilir, düzenleyebilir, silebilir; temiz/kirli durumunu takip edebilirsin.
- **Kombinler:** Temiz kıyafetlerinden kurallara dayalı öneriler alırsın. Öneriler stil profiline, havaya ve ne sıklıkla giydiğine göre sıralanır. Önerileri kaydedebilir, favorilere ekleyebilir veya kendi kombinini oluşturabilirsin.
- **Bugün Giydim:** Giydiğin kombini kaydedebilir, yanlışlıkla kaydettiysen hemen "Geri Al" diyebilirsin. Kullanım geçmişi liste ve takvim olarak görünür.
- **Hava durumu:** Konum izni verirsen veya bir şehir seçersen öneriler havaya göre sıralanır. Konum yalnızca uygulama açıkken ve şehir düzeyinde kullanılır.
- **Stil Kutusu ve alışveriş:** Dolabındaki eksik parçaları görür; mağazaların kendi arama sayfalarına gidebilir, alışveriş listesi ve aylık bütçe tutabilirsin. Uygulama ürün, fiyat veya stok göstermez.
- **Hatırlatmalar:** Günlük kombin, çamaşır ve uzun süredir giyilmeyen parçalar için yerel bildirimler. Tüm hatırlatmalar varsayılan olarak kapalıdır.

**Lütfen özellikle şunları dene ve geri bildirim ver:** fotoğraflı kıyafet ekleme, Bugün Giydim → Geri Al, hesap değiştirme, internetsiz kullanım, konum ve bildirim izinlerini reddetme.

### Bilinen sınırlamalar

- **Senkronizasyon:** Hesapla kullanırken veriler Firebase'de saklanır. Demo verileri hesaba taşınmaz.
- **Kamera:** Fotoğraflar yalnızca galeriden seçilebilir.
- **Dil:** Arayüz yalnızca Türkçe.
- **Uygulama ikonu:** İkon geçicidir; marka ikonu genel yayından önce gelecek.
- **Hava durumu:** Veriler Open-Meteo'nun ücretsiz API'sinden gelir; hizmetin kesintisinde son veri gösterilir veya öneriler havasız sıralanır.

### Bu sürümde eklenenler (geliştirme geçmişi)

- Kurallara dayalı kombin önerisi, stil profiline göre kişiselleştirme.
- Konum ve hava durumuna duyarlı sıralama (Open-Meteo, CC BY 4.0).
- Kaydedilen kombinler, favoriler, elle kombin oluşturma.
- Bugün Giydim, kullanım geçmişi ve dolap kullanım istatistikleri.
- Stil Kutusu: eksik parça analizi, kombin potansiyeli, istek listesi.
- Alışveriş asistanı: doğrulanmış mağaza arama bağlantıları, liste, bütçe, satın alma → gardırop.
- Yerel bildirimler ve bildirimden açılan ekranlarda kaydedilmemiş düzenlemelerin korunması.
- Tasarım yenilemesi ve erişilebilirlik iyileştirmeleri.
- Hesap izolasyonu denetimi (Firestore + Storage kural testleri) ve performans iyileştirmeleri.
- Yayın hazırlığı (bu commit):
  - Firebase yapılandırması derleme zamanında verilir; eksikse uygulama demo modunda açılır ve giriş ekranı durumu açıklar.
  - Android'de release imzalama `key.properties` dosyasından okunur, hedef API 36'ya yükseltildi ve bildirimler için R8 kuralları eklendi.
  - iOS'ta kamera kullanım metni eklendi; konum için "her zaman" izni koda hiç girmiyor.
  - Görünen ad her iki platformda "SmartClothes".
  - CI'da release AAB ve imzasız iOS arşivi üretiliyor.
