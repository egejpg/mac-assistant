# Karakter sprite'ları — çizim rehberi

Karakter 8 durumda görünüyor. Her durum için kısa bir döngü animasyonu gerekiyor.

| Klasör | Ne zaman görünür | Öneri (eczacılık dokunuşu) | Kare |
|---|---|---|---|
| `reading/` | PDF, kitap, slayt açık; Safari'de ders sayfası | Elinde kitap ya da kâğıt, gözleri satırlarda, ara sıra sayfa çeviriyor | 4 |
| `writing/` | Notlar, Word, Goodnotes, Notion, Google Dokümanlar | Defter ve kalem, eli hareket ediyor | 6 |
| `focus/` | Kronometre çalışırken | Önlük giymiş, havan-dövecek ile bir şey eziyor ya da tüp/şişe karıştırıyor 🧪 | 4 |
| `break/` | Kronometre duraklatıldığında (mola) | Çay/kahve içiyor, gerinip esniyor ☕ | 6 |
| `watching/` | YouTube, Netflix, video oynatıcı | Ekrana bakıyor, patlamış mısır | 4 |
| `listening/` | Spotify, Müzik | Kulaklık takmış, başını sallıyor 🎧 | 6 |
| `sleeping/` | Bir süre bilgisayara dokunulmadığında | Kitabın ya da masanın üstünde uyukluyor, "z" baloncukları | 4 |
| `neutral/` | Diğer her şey (Finder, Instagram, WhatsApp…) | Ayakta duruyor, göz kırpıyor | 4 |

Kare sayıları başlangıç önerisi. Daha az ya da fazla çizebilirsin, `config/animations.json` içinden değiştiririm.

## Dosya biçimi

```
assets/sprites/<klasör>/sheet.png
```

- Her durum için **tek bir PNG**: kareler **soldan sağa yan yana** dizili (yatay şerit), aralarında boşluk yok.
- **Kare boyutu: 64×64 piksel** (şerit 4 kareyse 256×64, 6 kareyse 384×64). Farklı bir boyutta çizdiysen sorun yok, söylemen yeterli.
- **Şeffaf arka plan**, kenar yumuşatma (anti-aliasing) yok. Ekranda 3 katına büyütülerek gösterilir.
- **Bütün durumlarda karakter aynı yerde dursun**: ayaklar aynı satırda, gövde ortası aynı sütunda. Yoksa durum değişince karakter zıplıyor gibi görünür.
- Aseprite'tan: *File → Export Sprite Sheet → Layout: Horizontal Strip*, padding 0.

Hepsinin hazır olmasını beklemene gerek yok. Eksik durumlarda önizleme yer tutucu bir karakter çizer, şeritleri tek tek ekleyebilirsin.

## Ekleme

1. PNG'leri yukarıdaki klasörlere koy ve repoya gönder.
2. Haber ver. Çekip `config/animations.json`'u kare sayılarına göre ayarlarım ve önizlemede kontrol ederim.

Referans fotoğrafları ve taslakları `assets/reference/` altına koyabilirsin. Bu klasör `.gitignore`'da, repoya girmez.
