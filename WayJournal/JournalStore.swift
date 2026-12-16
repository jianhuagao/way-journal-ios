import Foundation
import Observation

/// Observable app state. All mutations go through the pure
/// `StoreOperations` functions, then persist locally as JSON.
@MainActor
@Observable
final class JournalStore {
  private(set) var store: WayJournalStore
  private(set) var notice: String?
  private(set) var saveError: String?

  @ObservationIgnored
  private let persistence: JournalPersistence

  @ObservationIgnored
  private var noticeTask: Task<Void, Never>?

  init(persistence: JournalPersistence = .applicationSupport()) {
    self.persistence = persistence
    let result = persistence.load()
    store = result.store
    switch result.outcome {
    case .loaded, .freshInstall:
      break
    case .recoveredFromBackup:
      notice = "本地数据已从备份恢复。"
    case .recoveredEmptyAfterCorruption:
      notice = "本地数据文件损坏，已保留原文件并重新开始。"
    }
  }

  var data: WayJournalData {
    store.activeVehicle
  }

  func commit(_ nextStore: WayJournalStore, message: String) {
    store = nextStore
    persist()
    showNotice(message)
  }

  func commitData(_ nextData: WayJournalData, message: String) {
    commit(
      StoreOperations.updateActiveVehicle(
        store: store, nextData: nextData),
      message: message)
  }

  func switchVehicle(id: String) {
    guard id != store.activeVehicleID else { return }
    var next = store
    next.activeVehicleID = id
    commit(next, message: "已切换车辆。")
  }

  func showNotice(_ message: String) {
    notice = message
    noticeTask?.cancel()
    noticeTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(2.6))
      guard !Task.isCancelled else { return }
      self?.notice = nil
    }
  }

  func dismissNotice() {
    noticeTask?.cancel()
    notice = nil
  }

  private func persist() {
    do {
      try persistence.save(store)
      saveError = nil
    } catch {
      saveError = "本地保存失败：\(error.localizedDescription)"
      showNotice("本地保存失败，请检查设备存储空间。")
    }
  }
}
