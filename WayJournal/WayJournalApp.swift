import SwiftUI

@main
struct WayJournalApp: App {
  @State private var journal = JournalStore()

  var body: some Scene {
    WindowGroup {
      ContentView()
        .environment(journal)
    }
  }
}
