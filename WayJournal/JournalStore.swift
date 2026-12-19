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

  /// Called after every local save so sync can write out. Set by
  /// SyncStore; nil when sync has never been configured.
  @ObservationIgnored
  var onPersist: ((WayJournalStore) -> Void)?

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
    let previous = store
    store = nextStore
    persist()
    guard saveError == nil else {
      store = previous
      return
    }
    showNotice(message)
  }

  func commitData(_ nextData: WayJournalData, message: String) {
    commit(
      StoreOperations.updateActiveVehicle(
        store: store, nextData: nextData),
      message: message)
  }

  /// Replace the store with a synced/merged one. The pre-sync local
  /// copy is backed up first, and this does not echo back into sync
  /// as a local change.
  func applySyncedStore(_ nextStore: WayJournalStore) {
    persistence.savePreSyncBackup(store)
    store = nextStore
    persist(notifySync: false)
  }

  /// Modification time of the local store file, used to seed sync's
  /// idea of when local data last changed.
  var localStoreModifiedAt: Date? {
    let attributes = try? FileManager.default.attributesOfItem(
      atPath: persistence.storeURL.path)
    return attributes?[.modificationDate] as? Date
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

  private func persist(notifySync: Bool = true) {
    do {
      try persistence.save(store)
      saveError = nil
      if notifySync {
        onPersist?(store)
      }
    } catch {
      saveError = "本地保存失败：\(error.localizedDescription)"
      showNotice("本地保存失败，请检查设备存储空间。")
    }
  }
}
