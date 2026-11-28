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
  - Mesaj, bildirim ve arayüz metinleri; zamanlayıcı görünümü ve çalışma özeti (`Display`).
  - Ayakta ↔ oturma geçiş oynatıcısı (`TransitionPlayer`).
  - Kaldığı yerden devam: `EngineSnapshot` ve `AssistantStore`. Mac uyuyunca kronometre aradaki süreyi saymaz.
  - Sınav geri sayımı (`Exams`), çalışma serisi, haftalık özet, sessiz saatler, dokunma tepkisi (`poke`).

  Swift testleri hem Windows'ta (Swift 6.4.3) hem GitHub Actions'ta gerçek macOS'ta (Xcode 26.6, Swift 6.3.3) geçiyor. `.github/workflows/test.yml` her gönderimde çalışıyor.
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
  - Açılışta, **ilk tick'ten önce**, `greet(hour:now:)` çağırır. Böylece sınav geri sayımı selamdan sonra gelir.
  - Her saniye `tick(input:idleSeconds:now:)` çağırır.
  - Menü komutlarını `timer(_:now:)` ve `setTimerMode(_:)` ile iletir.
  - Kişi sınav ekleyip sildiğinde `exams`'i günceller.
  - Karaktere çift tıklanınca `poke(now:)` çağırır (tek tıklama not defteri; tek tıklama 250 ms bekleyip çift tıklama gelmezse uygulanır).
  - Dönen `EngineEvent`'leri uygular:
    - `.say` → `MessagesConfig.pick` ile balon. Balonlar **sıraya girer**: her biri ~4,5 sn görünür, sıra en fazla 3 balon tutar.
    - `.notify` → `MessagesConfig.notification` ile sistem bildirimi,
    - `.sessionRecorded` → `focusLog`'u diske yazmak,
    - `.stateChanged` → bilgi amaçlı; görsel geçişi `TransitionPlayer` yönetir.
  - Zamanlayıcı panelini ve menü çubuğunu `timerView(ui:now:)`, özeti `FocusSummary` ile çizer. Düğmenin komutu görünümden gelir.

  Bir tick içinde sıra şöyledir:
  1. Boşluk kontrolü.
  2. Zamanlayıcı olayları.
  3. Durum değişimi (uyanınca `wake`).
  4. Hatırlatıcılar: sınav geri sayımı (günde bir, uyurken değil), uzun aktivite, kişisel cümle.

  0 saniyelik oturum kaydedilmez. `stopwatch.quietUnderSeconds`'tan (60 sn) kısa oturum kaydedilir ama karakter bir şey demez, bildirim de çıkmaz.
- **Boşluk kuralı:** Tick'ler arası boşluk `stopwatch.pauseOnGapSeconds`'u (120 sn) aşarsa, yani Mac uyuduysa ya da uygulama kapalıysa, çalışan kronometre son tick anında molaya alınır ve aradaki süre sayılmaz. Boşluk 30 dk'yı da aşarsa oturum kaydedilip kapanır.
- **Sınav geri sayımı:** En yakın sınav `exams.remindWithinDays` (30) gün içindeyse günde bir kez `examCountdown`, `examTomorrow` ya da `examToday` söylenir. Gün farkı "yyyy-aa-gg" tarihleri üzerinden tamsayı aritmetiğiyle hesaplanır, saat diliminden etkilenmez. Hangi günde söylendiği snapshot'a yazılır, aynı gün yeniden açılışta tekrar edilmez.
- **Çalışma serisi:** Günde en az `streak.minMinutes` (10) dk çalışılan ardışık günler. İki mesaj var:
  - Bugün eşik bir oturumla aşılınca ve seri 2+ gün olunca `streakUp` söylenir, zamanlayıcı mesajlarından sonra.
  - Seri dünden sürüyorsa ama bugün henüz çalışılmadıysa, günün mesajlarıyla birlikte `streakKeep` söylenir.

  Özet metnine `ui.streakSuffix` eklenir.
- **Haftalık özet:** `weeklySummary.weekday` (7 = pazar) günü `hour` (18) saatinden sonra haftada bir kez söylenir. Geçen haftadan fazlaysa `weeklyUp`, azsa `weeklyDown`, değilse `weeklySummary`. O hafta hiç çalışılmadıysa susar.
- **Sessiz saatler (`quietHours`, 00–07):**
  - Susanlar: kişisel cümle, uzun aktivite, günlük mesajlar ve haftalık özet. Günlük mesajlar sabaha ertelenir.
  - Uyanıksa gecede bir `bedtime` söylenir. Gece açılışta selam verildiyse o gece `bedtime` denmez.
  - Etkilenmeyenler: kullanıcının başlattığı şeyler (zamanlayıcı, dokunma, uyanma).
- **Dokunma (`poke`):** `poke.cooldownSeconds` (20) içinde tekrar konuşmaz. Duruma göre `poke`, `pokeFocus` ya da `pokeSleeping` söylenir.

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
  - Menü içeriği önizlemedeki taslağın aynısı (menü çubuğundaki duruma tıkla):
    1. Karakterin durumu, zamanlayıcı evresi ve süresi.
    2. `timerView`'dan gelen üç düğme.
    3. Kronometre/Pomodoro seçimi; zamanlayıcı meşgulken kilitli.
    4. Not defteri (⇧⌘N), Sınavlar….
    5. Karakteri kilitle, Mac açılınca başlat.
    6. Çık.
- **Öndeki uygulama:** `NSWorkspace.shared.notificationCenter` üzerinden `didActivateApplicationNotification` dinlenir ve `bundleIdentifier` ile `localizedName` → `ActivityInput` oluşturulur.
- **Sekme başlığı:** Yalnızca `ActivityMapper.isBrowser` true dönerse okunur. Öncelik Safari'de (kullanıcının varsayılan tarayıcısı): `tell application "Safari" to name of current tab of front window`. Chromium tabanlı tarayıcılar da AppleScript ile okunur. Otomasyon izni her tarayıcı için ayrı istenir ve `NSAppleEventsUsageDescription` gerekir. Firefox AppleScript desteklemez, onda Erişilebilirlik API'si (`AXTitle`) kullanılır.
- **Boşta süresi:** `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .null)` kullanılır, izin gerektirmez. Uygulama 1 saniyede bir tick atar.
- **Animasyon:** Sprite şeridi `CGImage.cropping(to:)` ile karelere bölünür ve önbelleğe alınır. Her karede önce `TransitionPlayer.update(target:now:)` çağrılır. Çıkan `pose` karesi `AnimationSpec.frameIndex(at: now - poseSince, …)` ile seçilip çizilir. `overlayFrame` nil değilse bulut şeridinin o karesi aynı konuma, pozun üstüne çizilir. Bulut sürerken zamanlayıcı en kısa kare süresine (70 ms) göre uyanmalı. Zamanlayıcı yalnızca kare değişeceği zaman uyanır, gizliyken ya da ekran kilitliyken durur. Pixel art için `interpolation(.none)` kullanılır.
- **Kalıcı veri:** `AssistantStore(directory: ~/Library/Application Support/MacAssistant/)` ile tutulur. Dosyalar `notes.json`, `focus-log.json`, `engine.json` ve `exams.json`. Açılış adımları:
  1. `loadAll(now:)` çağrılır. Bozuk bir dosya kenara alınır ve `recovered` listesine eklenir.
  2. Yüklenenler `AssistantEngine(… focusLog:snapshot:exams:)`'a verilir.

  `engine.snapshot` her zamanlayıcı komutundan sonra, dakikada bir ve kapanışta yazılır.
- **Sınav listesi:** Menüden açılan küçük bir pencere: liste (tarihe göre, kalan gün, 30 gün içindekiler vurgulu), silme, ad ve tarih girişi. Önizlemedeki "Sınavlar" penceresi taslak.
- **Menü çubuğu ikonu:** `timerView(...).menuBar` gösterilir (⏱ 0:52:10 / 🍅 24:59). `nil` ise yalnızca ikon görünür.
- **Bildirimler:** `UNUserNotificationCenter` ile.
- **Teslim:** Uygulama imzasızsa (macOS 15 ve sonrası) kişinin Sistem Ayarları → Gizlilik ve Güvenlik → "Yine de Aç" adımını izlemesi gerekir. Uygulama yeniden imzalanırsa Otomasyon ve Erişilebilirlik izinleri sıfırlanabilir. Güncellemelerde aynı imza kimliği kullanılmalı.
