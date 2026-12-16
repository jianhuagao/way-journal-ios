import SwiftUI

@main
struct WayJournalApp: App {
  @State private var journal: JournalStore
  @State private var background = BackgroundStore()
  @State private var sync: SyncStore

  init() {
    let journal = JournalStore()
    _journal = State(initialValue: journal)
    _sync = State(initialValue: SyncStore(journal: journal))
  }

  var body: some Scene {
    WindowGroup {
      ContentView()
        .environment(journal)
        .environment(background)
        .environment(sync)
        // All dates/months render in Chinese with Arabic numerals,
        // regardless of the system language.
        .environment(\.locale, Locale(identifier: "zh_CN"))
    }
  }
}
