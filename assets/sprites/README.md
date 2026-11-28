# Karakter sprite'ları

Karakter 8 durumda görünüyor. Her durumun kendine ait kısa bir döngü animasyonu var. **Sekiz durumun hepsi eklendi.**

| Klasör | Ne zaman görünür | Duruş | Kare | Kare süreleri (ms) | Durum |
|---|---|---|---|---|---|
| `neutral/` | Diğer her şey (Finder, Instagram, WhatsApp…) | Ayakta, göz kırpıyor | 4 | 2200 / 70 / 120 / 70 | ✅ eklendi |
| `reading/` | PDF, kitap, slayt; Safari'de ders sayfası | Pufta, okuyor, sayfa çeviriyor | 4 | 700 / 700 / 300 / 700 | ✅ eklendi |
| `writing/` | Notlar, Word, Goodnotes, Notion, Google Dokümanlar | Pufta, not alıyor | 6 | 220 / 220 / 220 / 220 / 220 / 350 | ✅ eklendi |
| `focus/` | Kronometre çalışırken | Ayakta, önlüklü, havan-dövecek | 4 | 160 / 160 / 160 / 160 | ✅ eklendi |
| `break/` | Kronometre duraklatıldığında (mola) | Pufta, çay içip esniyor | 6 | 600 / 700 / 500 / 300 / 900 / 300 | ✅ eklendi |
| `watching/` | YouTube, Netflix, video oynatıcı | Pufta, patlamış mısır | 4 | 400 / 300 / 600 / 900 | ✅ eklendi |
| `listening/` | Spotify, Müzik | Pufta, kulaklıklı, notalar | 6 | 250 ×6 | ✅ eklendi |
| `sleeping/` | Bir süre bilgisayara dokunulmadığında | Pufta uyukluyor, "z" baloncukları | 4 | 700 / 700 / 900 / 700 | ✅ eklendi |

Süreler `config/animations.json` içinde `durationsMs` olarak tutulur.

## Geçiş bulutu

| Klasör | Ne zaman | Kare | Kare süreleri (ms) | Durum |
|---|---|---|---|---|
| `transition/` | Ayakta (`neutral`, `focus`) ↔ oturma (diğer altısı) geçişinde | 4 | 70 / 110 / 100 / 90, bir kez | ✅ eklendi |

Bu bir durum değil, karakterin **üstüne** çizilen bir efekt. `config/animations.json`'da `states` altında değil, ayrı bir `transition` anahtarı altında tutuluyor.

- 1. kare eski pozun üstünde görünür. Poz 2. karenin başında yeni duruma döner. 3. ve 4. kare yeni pozun üstünde görünür. Bulut bitince yeni durumun animasyonu normal şekilde devam eder.
- Aynı gruptaki durumlar arasında bulut oynamaz, 150 ms'lik solma efekti kullanılır.
- Bulut sürerken durum yeniden değişirse bulut baştan başlamaz. Önce biter, sonra yeni geçiş oynar.

## Dosya biçimi

```
assets/sprites/<klasör>/sheet.png
```

- Her durum için **tek bir PNG**: kareler **soldan sağa yan yana** dizili (yatay şerit), aralarında boşluk yok.
- **Kare boyutu: 128×128 piksel.** Şerit genişliği "kare sayısı × 128" (4 kare → 512×128, 6 kare → 768×128). Bütün durumlar aynı kare boyutunda olmalı.
- **Şeffaf arka plan** (RGBA PNG), kenar yumuşatma yok. Ekranda **1,5 katına** büyütülerek gösterilir (192×192).
- **En alt piksel** (ayaklar ya da puf) bütün durumlarda aynı satırda: **y=126**. Böylece durum değişince karakter zıplamaz.
- `break` ve `listening`'in bazı karelerinde kollar ya da notalar karenin en üst satırına kadar çıkıyor. Bu bilerek yapıldı, kırpılmamalı.
- Aseprite'tan: *File → Export Sprite Sheet → Layout: Horizontal Strip*, padding 0.

Boyut, RGBA biçimi ve süre listesinin kare sayısıyla uyuşması hem Swift hem JS testlerinde kontrol ediliyor. Yanlış boyutta bir şerit eklenirse test hangi dosya olduğunu söyler.

## Güncelleme

1. PNG'yi ilgili klasördeki `sheet.png`'nin üstüne yaz. Kare sayısı ya da süreler değiştiyse bunları da belirt.
2. `config/animations.json` güncellenir, testler çalıştırılır ve önizlemede süreler ölçülür.

Referans fotoğrafları ve taslaklar `assets/reference/` altına konabilir. Bu klasör `.gitignore`'da, repoya girmez.
