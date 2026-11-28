# Mac Asistanı

Tek bir kişiye hediye edilecek bir macOS masaüstü karakteri. Ekranın bir köşesinde duran pixel art bir karakter, öndeki uygulamaya bakarak animasyonunu değiştirir (okuyor, not alıyor, izliyor, dinliyor, uyuyor). Yanında bir çalışma kronometresi (isteğe bağlı Pomodoro), GitHub tarzı bir çalışma ısı haritası, bir not defteri ve konuşma balonları var. App Store'a çıkmayacak, `.app` olarak doğrudan teslim edilecek.

## Kullanıcı

Uygulamayı kullanacak kişi **eczacılık öğrencisi**, kod yazmıyor. Ders çalışırken PDF açıyor (Önizleme), not alıyor ve kronometre çalıştırıyor. Varsayılan tarayıcısı Safari. Bütün durumlar, eşlemeler ve metinler buna göre seçildi. Kodlamaya özgü bir şey eklenmemeli. Karakteri repo sahibi çiziyor ve hazır oldukça `assets/sprites/` altına ekliyor.

## Güncel durum (2026-11-29)

**Bitenler (Windows'ta yapıldı ve test edildi):**
- `core/` (AssistantCore):
  - Bütün parçaları birlikte yürüten **`AssistantEngine`**.
  - Durum makinesi ve uygulama/site eşleyici.
  - Kronometre ve Pomodoro.
  - Çalışma kaydı ve ısı haritası verisi, notlar, JSON dosya deposu.
  - Mesaj ve bildirim şablonları.
  - Ayakta ↔ oturma geçiş oynatıcısı (`TransitionPlayer`).

  Swift testleri Windows'ta geçiyor (Swift 6.4.3).
- `preview/`: tarayıcıda çalışan davranış prototipi ve JS çekirdeği. Arayüz yalnızca motoru çağırıyor. JS testleri ve tarayıcı senaryoları geçiyor.
- `assets/sprites/`: sekiz durumun hepsi ve geçiş bulutu çizildi (128×128, ekranda 1,5 kat). Süreler `config/animations.json`'da.

**Sıradaki adım:** `app/` altında macOS uygulaması (AppKit/SwiftUI katmanı). Henüz hiç yazılmadı ve yalnızca Mac'te derlenebiliyor. Kurulum adımları `app/README.md`'de, teknik notlar aşağıdaki "Mac'te yapılacaklar" bölümünde. Mac'e geçince ilk iş `cd core && swift test` ile çekirdeğin orada da geçtiğini doğrulamak.

## Temel kararlar

- **Yapay zekâ çalışma anında kullanılmıyor.** Bütün animasyon kareleri önceden üretilip `assets/sprites/` altına konuyor.
- **Ekran okunmuyor.** Aktivite, öndeki uygulamanın bundle ID'sinden anlaşılıyor. Tarayıcılarda buna ek olarak sekme başlığına bakılıyor.
- **Native uygulama:** Swift ve SwiftUI ile AppKit. Electron kullanılmıyor.
- **Mantık platformdan bağımsız.** `core/` yalnızca Foundation kullanıyor, böylece Windows'ta da derlenip test edilebiliyor.

## Klasör yapısı

```
config/          Tek doğruluk kaynağı. Hem önizleme hem Mac uygulaması bu JSON'ları okur.
  app-mapping.json   uygulama/site → durum
  behavior.json      süreler (geçiş gecikmesi, uyku eşiği, pomodoro, hatırlatıcılar)
  animations.json    durum başına sprite şeridi, kare sayısı, fps
  messages.json      konuşma balonu metinleri (olay → cümle listesi)
spec/            Swift ve JS'in birebir aynı davranmasını sağlayan ortak test senaryoları
core/            Swift Package "AssistantCore" (yalnızca Foundation)
preview/         Tarayıcıda çalışan davranış prototipi ve JS çekirdeği (core/'un aynası)
assets/sprites/  <durum>/sheet.png yatay şeritleri (format: assets/sprites/README.md)
app/             (Mac'te) Xcode projesi, AssistantCore'u yerel paket olarak kullanır
```

## Kurallar

1. **`core/` içine AppKit, SwiftUI, Combine ya da CoreGraphics import edilmez.** Yalnızca Foundation. Platforma bağlı her şey `app/` içine yazılır.
2. **`core/` içindeki kod saati kendisi okumaz.** `Date()` çağırmak yerine `now:` parametresi alır. Böylece test edilebilir ve önizlemede zaman hızlandırılabilir.
3. **Swift ve JS çekirdekleri aynalanır.** Durum makinesi, eşleyici (mapper) ya da Pomodoro davranışı değişirse:
   - `core/Sources/AssistantCore/X.swift` ve `preview/js/core/x.js` birlikte güncellenir,
   - `spec/*-cases.json` dosyasına senaryo eklenir,
   - iki test paketi de çalıştırılır.
4. **Ayarlar kodda değil `config/` altında tutulur.** Yeni bir süre ya da eşik gerekiyorsa önce ilgili JSON'a eklenir.
5. Arayüz metinleri ve kod yorumları Türkçe yazılır. Tanımlayıcılar (değişken, fonksiyon adları) İngilizce olur.

## Davranış özeti

- **Motor (`AssistantEngine`):** Uygulamanın beyni. Eşleyiciyi, durum makinesini, kronometreyi ve Pomodoro'yu birlikte yürütür. Mesajlara, bildirimlere ve oturum kaydına karar verir. Platform katmanı yalnızca şunları yapar:
  - Her saniye `tick(input:idleSeconds:now:)` çağırır.
  - Menü komutlarını `timer(_:now:)` ve `setTimerMode(_:)` ile iletir.
  - Açılışta `greet(hour:)` çağırır.
  - Dönen `EngineEvent`'leri uygular:
    - `.say` → `MessagesConfig.pick` ile balon,
    - `.notify` → `MessagesConfig.notification` ile sistem bildirimi,
    - `.sessionRecorded` → `focusLog`'u diske yazmak,
    - `.stateChanged` → bilgi amaçlı; görsel geçişi `TransitionPlayer` yönetir.

  Bir tick içinde sıra şöyledir: zamanlayıcı olayları, durum değişimi (uyanınca `wake`), hatırlatıcılar (uzun aktivite, kişisel cümle). 0 saniyelik oturum kaydedilmez ve onun için bildirim de çıkmaz.

- **Durum önceliği:** zamanlayıcı sinyali (odak/mola) > uyku > öndeki uygulamanın durumu. Uyku için boşta kalma süresinin eşiği geçmesi gerekir. Eşik `idleSleepSecondsByState[durum]` ya da `idleSleepSeconds`'tır. Okurken eşik daha uzundur, çünkü PDF okurken fare kıpırdamaz. `sleepExemptStates` içindeki durumlar hiç uyumaz.
- **Geçişler:** Aktiviteden aktiviteye geçişler `switchDelaySeconds` kadar gecikmeli uygulanır (hızlı alt-tab titreşimini önlemek için). Zamanlayıcı, uykuya geçiş ve uyanma anında olur.
- **Ekrandaki poz (`TransitionPlayer`):** Durum makinesinin verdiği mantıksal durumu ekranda gösterilen poza çevirir. Ayakta (`neutral`, `focus`) ile oturan durumlar arasında `transition` bulutu bir kez oynar ve karakterin üstüne çizilir. Poz `swapAtFrame` karesinin başında yeni duruma döner. Bulut sürerken durum değişirse bulut baştan başlamaz, bitince en son duruma yeni geçiş oynar. Aynı grupta bulut yok, `fade` → `transitionMs`'lik solma. Mesajlar ve hatırlatıcılar mantıksal durum değişimine bağlıdır, poza değil. Zaman monoton bir saattir (saniye, Mac'te `CACurrentMediaTime`), simülasyon ya da duvar saati değildir.
- **Kronometre (varsayılan zamanlayıcı):** Çalışırken `focus`, duraklatılınca `break` sinyali verir. Çalışılan süre `breakReminderMinutes` katlarına ulaşınca `breakSuggested` olayı gelir, bir tick'te en fazla bir öneri olur. `autoStopPausedMinutes` boyunca duraklatılmış kalırsa oturum, duraklatıldığı anda bitmiş sayılır ve `autoStopped` olayı gelir. Kronometre ve Pomodoro aynı anda çalışmaz.
- **Eşleyici:** Önce bundle ID'ye, sonra uygulama adı ya da alias'a bakar (büyük-küçük harf duyarsız). Tarayıcılarda `sites` listesi sırayla taranır ve ilk eşleşme kazanır. Bu yüzden `YouTube Music` girdisi `YouTube`'dan önce gelir.
- **Pomodoro:** Odak bitince mola kendiliğinden başlar, mola bitince zamanlayıcı `idle` durumuna döner. `tick`, Mac uykudan uyandığında kaçırılan evreleri sırayla işler. Yarıda durdurulan odak, geçen süre kadar bir oturum olarak kaydedilir.

## Komutlar

```bash
# JS çekirdek testleri (Windows/Mac)
cd preview && npm test

# Önizleme: http://localhost:5173/preview/
node preview/serve.js

# Swift çekirdek testleri (Windows'ta Swift araç zinciri, Mac'te Xcode ile)
cd core && swift test
```

Windows'ta `WinSDK.swiftmodule ... 'wchar_t' broken by a context change` uyarıları Swift araç zincirinin kendisinden gelir ve yok sayılabilir. Bizim kodumuz uyarısız derlenmeli.

## Mac'te yapılacaklar (app/)

Mac katmanı ince tutulur. Mantık `AssistantEngine`'de olduğu için `app/` yalnızca girdiyi toplar, motoru çağırır, olayları uygular ve çizer. Önizlemedeki `preview/js/app.js` bunun çalışan bir örneği: `applyEvents` ve `frame` fonksiyonları Mac'teki karşılıklarının taslağı. Motorun zaman girdisi duvar saatidir (`Date`). `TransitionPlayer`'ın zaman girdisi monoton saattir.

- **Pencere:** `NSPanel` ya da `NSWindow` olacak. `styleMask: .borderless`, `isOpaque = false`, `backgroundColor = .clear`, `level = .floating`, `hasShadow = false`. `collectionBehavior` için `[.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]` kullanılacak.
- **Kilit modu:** `ignoresMouseEvents = true` açıkken karakter sürüklenemez. Bu yüzden menü çubuğunda bir "Kilitle/Taşı" anahtarı olacak.
- **Menü çubuğu:** `MenuBarExtra` ile, Info.plist'te `LSUIElement = YES`. Açılışta başlatma için `SMAppService.mainApp.register()`.
- **Öndeki uygulama:** `NSWorkspace.shared.notificationCenter` üzerinden `didActivateApplicationNotification` dinlenir ve `bundleIdentifier` ile `localizedName` → `ActivityInput` oluşturulur.
- **Sekme başlığı:** Yalnızca `ActivityMapper.isBrowser` true dönerse okunur. Öncelik Safari'de (kullanıcının varsayılan tarayıcısı): `tell application "Safari" to name of current tab of front window`. Chromium tabanlı tarayıcılar da AppleScript ile okunur. Otomasyon izni her tarayıcı için ayrı istenir ve `NSAppleEventsUsageDescription` gerekir. Firefox AppleScript desteklemez, onda Erişilebilirlik API'si (`AXTitle`) kullanılır.
- **Boşta süresi:** `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .null)` kullanılır, izin gerektirmez. Uygulama 1 saniyede bir tick atar.
- **Animasyon:** Sprite şeridi `CGImage.cropping(to:)` ile karelere bölünür ve önbelleğe alınır. Her karede önce `TransitionPlayer.update(target:now:)` çağrılır. Çıkan `pose` karesi `AnimationSpec.frameIndex(at: now - poseSince, …)` ile seçilip çizilir. `overlayFrame` nil değilse bulut şeridinin o karesi aynı konuma, pozun üstüne çizilir. Bulut sürerken zamanlayıcı en kısa kare süresine (70 ms) göre uyanmalı. Zamanlayıcı yalnızca kare değişeceği zaman uyanır, gizliyken ya da ekran kilitliyken durur. Pixel art için `interpolation(.none)` kullanılır.
- **Kalıcı veri:** `~/Library/Application Support/MacAssistant/` altında `notes.json`, `focus-log.json`, `stopwatch.json` ve `pomodoro.json` tutulur, hepsi `JSONFileStore` ile okunup yazılır. Açılışta bunlar `AssistantEngine(… focusLog:stopwatch:pomodoro:timerMode:)`'a verilir. Kronometre her komuttan sonra kaydedilir, böylece uygulama kapanıp açılsa da oturum kaybolmaz.
- **Menü çubuğu ikonu:** Kronometre çalışırken geçen süre gösterilir (⏱ 0:52:10).
- **Bildirimler:** `UNUserNotificationCenter` ile.
- **Teslim:** Uygulama imzasızsa (macOS 15 ve sonrası) kişinin Sistem Ayarları → Gizlilik ve Güvenlik → "Yine de Aç" adımını izlemesi gerekir. Uygulama yeniden imzalanırsa Otomasyon ve Erişilebilirlik izinleri sıfırlanabilir. Güncellemelerde aynı imza kimliği kullanılmalı.
