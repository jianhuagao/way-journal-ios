import Combine
import SwiftUI

enum AppTab: Hashable, CaseIterable {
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

  @AppStorage("clearTabBar") private var clearTabBar = true
  @Environment(\.horizontalSizeClass) private var widthClass
  @Environment(\.verticalSizeClass) private var heightClass
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.dynamicTypeSize) private var textSize
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

  @State private var barHeight: CGFloat = 65
  @State private var keyboardVisible = false

  private var useClearBar: Bool {
    clearTabBar && widthClass == .compact && heightClass == .regular &&
      !reduceTransparency && !textSize.isAccessibilitySize && !voiceOver
  }

  var body: some View {
    TabView(selection: $selectedTab) {
      Tab("概览", systemImage: "house", value: AppTab.dashboard) {
        DashboardView(selectedTab: $selectedTab)
          .toolbarVisibility(useClearBar ? .hidden : .automatic, for: .tabBar)
      }
      Tab("分析", systemImage: "chart.bar", value: AppTab.reports) {
        ReportsView()
          .toolbarVisibility(useClearBar ? .hidden : .automatic, for: .tabBar)
      }
      Tab(
        "记录", systemImage: "plus.circle", value: AppTab.record
      ) {
        RecordView()
          .toolbarVisibility(useClearBar ? .hidden : .automatic, for: .tabBar)
      }
      Tab("手册", systemImage: "book", value: AppTab.history) {
        HistoryView(selectedTab: $selectedTab)
          .toolbarVisibility(useClearBar ? .hidden : .automatic, for: .tabBar)
      }
      Tab("设置", systemImage: "gearshape", value: AppTab.settings) {
        SettingsView()
          .toolbarVisibility(useClearBar ? .hidden : .automatic, for: .tabBar)
      }
    }
    .environment(\.journalBottomClearance, useClearBar && !keyboardVisible ? barHeight + 12 : 0)
    .overlay(alignment: .bottom) {
      if useClearBar && !keyboardVisible {
        ClearJournalTabs(selected: $selectedTab)
          .padding(.horizontal, 18).padding(.bottom, 5)
          .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            if height > 0 { barHeight = height }
          }
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
      keyboardVisible = true
    }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
      keyboardVisible = false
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

private struct ClearJournalTabs: View {
  @Binding var selected: AppTab
  @Environment(\.layoutDirection) private var direction
  @GestureState private var touching = false
  @State private var hovering = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private func item(_ tab: AppTab) -> (String, String) {
    switch tab {
    case .dashboard: ("概览", "house")
    case .reports: ("分析", "chart.bar")
    case .record: ("记录", "plus.circle")
    case .history: ("手册", "book")
    case .settings: ("设置", "gearshape")
    }
  }

  private var lifted: Bool { !reduceMotion && (touching || hovering) }

  // One moving lens below all five labels keeps glass from obscuring
  // neighboring icons, even when jumping across several tabs.
  private var selectionLens: some View {
    GeometryReader { proxy in
      let tabs = AppTab.allCases
      let width = proxy.size.width / CGFloat(tabs.count)
      let index = tabs.firstIndex(of: selected) ?? 0
      let slot = direction == .rightToLeft ? tabs.count - 1 - index : index
      let cream = Color(red: 1, green: 0.96, blue: 0.86)
      Capsule()
        .fill(cream.opacity(0.64))
        .glassEffect(.regular.tint(cream.opacity(0.35)), in: .capsule)
        .overlay { Capsule().strokeBorder(.white.opacity(0.5), lineWidth: 1) }
        .frame(width: width, height: proxy.size.height)
        .phaseAnimator([false, true], trigger: selected) { lens, pulse in
          lens.scaleEffect(reduceMotion ? 1 : (pulse ? 1.12 : 1.035))
        } animation: { pulse in
          pulse ? .easeOut(duration: 0.12) : .spring(duration: 0.34, bounce: 0.32)
        }
        .position(x: width * (CGFloat(slot) + 0.5), y: proxy.size.height / 2)
        .animation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.18), value: selected)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  var body: some View {
    HStack(spacing: 0) {
      ForEach(AppTab.allCases, id: \.self) { tab in
        let active = tab == selected
        let label = item(tab)
        Button {
          selected = tab
        } label: {
          VStack(spacing: 3) {
            Image(systemName: label.1)
              .symbolVariant(active ? .fill : SymbolVariants.none)
              .font(.system(size: 20, weight: .medium))
            Text(label.0).font(.caption2.weight(.semibold))
          }
          .foregroundStyle(active ? Color.journalInk : Color.white)
          .scaleEffect(active && !reduceMotion ? 1.09 : 1)
          .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.32), value: active)
          .frame(maxWidth: .infinity, minHeight: 50)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .background { selectionLens }
    .padding(5)
    .sensoryFeedback(.selection, trigger: selected)
    .background {
      Color.clear
        .glassEffect(.clear.tint(.black.opacity(selected == .dashboard ? 0.32 : 0.55)), in: .capsule)
        .allowsHitTesting(false)
    }
    .scaleEffect(x: lifted ? 1.025 : 1, y: lifted ? 1.08 : 1)
    .animation(.spring(duration: lifted ? 0.19 : 0.4, bounce: lifted ? 0.16 : 0.35), value: lifted)
    .onHover { hovering = $0 }
    .simultaneousGesture(
      DragGesture(minimumDistance: 0)
        .updating($touching) { _, pressed, _ in pressed = true }
    )
  }
}
