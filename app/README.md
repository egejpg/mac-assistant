# app/ — macOS uygulaması (Mac'te oluşturulacak)

Bu klasör şimdilik boş. Xcode projesi Mac'te buraya kurulur:

1. Xcode'da *File → New → Project → macOS → App*. Ad `MacAssistant`, Interface SwiftUI, konum `app/`.
2. *File → Add Package Dependencies → Add Local…* ile `../core` seçilir ve `AssistantCore` eklenir.
3. `config/*.json` ve `assets/sprites/` uygulama paketine kaynak olarak eklenir (klasör referansı).
4. Info.plist'e `LSUIElement = YES` eklenir: Dock'ta görünmez, yalnızca menü çubuğunda durur.

Yapılacakların listesi ve teknik notlar kökteki `CLAUDE.md` dosyasının "Mac'te yapılacaklar" bölümünde.
