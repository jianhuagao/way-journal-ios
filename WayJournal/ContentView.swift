import SwiftUI

enum AppTab: Hashable {
  case dashboard
  case reports
  case record
  case history
  case settings
}

struct ContentView: View {
  @Environment(JournalStore.self) private var journal
  @Environment(BackgroundStore.self) private var background
  @Environment(SyncStore.self) private var sync
  @Environment(\.scenePhase) private var scenePhase
  @State private var selectedTab: AppTab = .dashboard
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    TabView(selection: $selectedTab) {
      Tab("概览", systemImage: "house", value: AppTab.dashboard) {
        DashboardView(selectedTab: $selectedTab)
      }
      Tab("分析", systemImage: "chart.bar", value: AppTab.reports) {
        ReportsView()
      }
      Tab(
        "记录", systemImage: "plus.circle", value: AppTab.record
      ) {
        RecordView()
      }
      Tab("流水", systemImage: "clock", value: AppTab.history) {
        HistoryView(selectedTab: $selectedTab)
      }
      Tab("设置", systemImage: "gearshape", value: AppTab.settings) {
        SettingsView()
      }
    }
    .overlay(alignment: .top) {
      if let notice = journal.notice {
        NoticeToast(message: notice) {
          journal.dismissNotice()
        }
        .padding(.top, 8)
      }
    }
    .animation(
      Design.spring(reduceMotion: reduceMotion),
      value: journal.notice
    )
    .sensoryFeedback(.success, trigger: journal.notice) { _, new in
      new != nil
    }
    .environment(
      \.backgroundTextColor, background.resolvedTextColor
    )
    .task {
      sync.syncNow()
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        sync.syncNow()
      }
    }
  }
}

#Preview {
  let journal = JournalStore()
  ContentView()
    .environment(journal)
    .environment(BackgroundStore())
    .environment(SyncStore(journal: journal))
}
