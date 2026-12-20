# Ticari Android ve iOS sürümü

Release derlemesi hem hava hem şehir araması için smartWeather kullanır.
Geliştirme ve testlerde Open-Meteo varsayılandır. Ticari dağıtımda debug veya profile kullanmayın.
Eski OpenMeteo sınıf isimleri ortak veri biçimiyle uyumluluk için korundu.

1. Firebase projesini ve faturalandırmayı doğrulayın. Cloud Billing → Budgets & alerts bölümünde yalnız bu projeyi seçin. Önerilen aylık tutar 10 USD veya hesap para birimindeki karşılığı. Gerçek harcama %50, %90 ve %100 eşiklerinde alıcıları doğrulayın. Uyarılar harcamayı durdurmaz.
2. https://www.weatherapi.com/pricing.aspx adresinde ticari kullanım ve kotayı kontrol edin. Anahtarı depoya, Flutter'a veya komut satırı argümanlarına yazmayın.
3. Node 22 ve Firebase CLI ile depo kökünde çalıştırın. PROJECT_ID yerine doğrulanan proje kimliğini kullanın.

```sh
(cd weather-functions && npm install && npm test)
firebase functions:secrets:set WEATHER_API_KEY --project PROJECT_ID
firebase deploy --only functions:smartWeather --project PROJECT_ID
flutter run --dart-define=USE_WEATHER_GATEWAY=true
```

4. Oturum açıp şehir araması, GPS, sıcaklık, yağış, çevrimdışı önbellek ve oturum değişimini doğrulayın. Yetkisiz POST 401 dönmeli. Gizlilik metninde yuvarlanmış konum ve şehir sorgusunun Firebase üzerinden WeatherAPI'ye gönderildiğini açıklayın.
5. WeatherAPI panelinde iki işlem toplamını aylık 100.000 çağrıya göre izleyin. 1.000 kullanıcı × 30 gün × 3 önbellek dışı sorgu = 90.000 çağrı. Şehir araması ve tekrarlar için 10.000 kalır. Sunucu örneği sınırı çağrı kotası değildir. Yayın öncesi kötüye kullanım için kullanıcı bazlı hız sınırı değerlendirin.
6. İlk ay haftalık olarak Billing raporunu, Storage çıkış trafiğini ve Firestore okuma sayısını kontrol edin. 1.000 aktif kullanıcıda ölçümleri yeniden değerlendirin.
