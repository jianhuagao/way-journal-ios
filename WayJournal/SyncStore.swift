import Foundation
import Observation
import UIKit

/// iCloud Drive folder sync.
///
/// The unsigned sideload build cannot carry CloudKit/ubiquity
/// entitlements, so sync is one JSON file in a folder the user picks
/// (ideally inside iCloud Drive, which then moves it between
/// devices). Local data is never discarded: pulls and merges back
/// the local store up first, and any failure leaves local data and
/// the sync file exactly as they were.
@MainActor
@Observable
final class SyncStore {
  enum Status: Equatable {
    case disabled
    case syncing
    case synced(Date)
    case waitingDownload
    case failed(String)
  }

  private(set) var status: Status = .disabled
  private(set) var folderName: String?

  var isEnabled: Bool { bookmarkData != nil }

  var statusText: String {
    switch status {
    case .disabled:
      "未开启"
    case .syncing:
      "同步中…"
    case .synced(let date):
      "已同步 · \(Format.dateTime(date))"
    case .waitingDownload:
      "等待 iCloud 下载同步文件…"
    case .failed(let reason):
      "同步失败：\(reason)"
    }
  }

  @ObservationIgnored
  private weak var journal: JournalStore?
  @ObservationIgnored
  private var bookmarkData: Data?
  @ObservationIgnored
  private var lastSyncedAt: Date?
  @ObservationIgnored
  private var lastLocalModifiedAt: Date
  @ObservationIgnored
  private var debounceTask: Task<Void, Never>?
  @ObservationIgnored
  private var isSyncing = false
  @ObservationIgnored
  private var rerunRequested = false

  private static let fileName = "way-journal-sync.json"
  private enum DefaultsKey {
    static let bookmark = "syncFolderBookmark"
    static let folderName = "syncFolderName"
    static let lastSyncedAt = "syncLastSyncedAt"
    static let lastLocalModifiedAt = "syncLastLocalModifiedAt"
  }

  init(journal: JournalStore) {
    self.journal = journal
    let defaults = UserDefaults.standard
    bookmarkData = defaults.data(forKey: DefaultsKey.bookmark)
    folderName = defaults.string(forKey: DefaultsKey.folderName)
    if defaults.object(forKey: DefaultsKey.lastSyncedAt) != nil {
      lastSyncedAt = Date(
        timeIntervalSince1970: defaults.double(
          forKey: DefaultsKey.lastSyncedAt))
    }
    if defaults.object(forKey: DefaultsKey.lastLocalModifiedAt)
      != nil
    {
      lastLocalModifiedAt = Date(
        timeIntervalSince1970: defaults.double(
          forKey: DefaultsKey.lastLocalModifiedAt))
    } else {
      lastLocalModifiedAt =
        journal.localStoreModifiedAt ?? .distantPast
    }
    if isEnabled {
      status = lastSyncedAt.map(Status.synced) ?? .syncing
    }
    journal.onPersist = { [weak self] _ in
      self?.localDidSave()
    }
  }

  // MARK: Configuration

  /// Remember the sync file itself (security-scoped bookmark) and
  /// sync immediately. Picking a whole iCloud Drive folder does not
  /// complete on sideloaded builds without iCloud entitlements, so
  /// sync binds to one file the user creates or picks instead.
  @discardableResult
  func enable(fileURL: URL) -> Bool {
    let accessing = fileURL.startAccessingSecurityScopedResource()
    defer {
      if accessing {
        fileURL.stopAccessingSecurityScopedResource()
      }
    }
    guard let bookmark = try? fileURL.bookmarkData() else {
      status = .failed("无法保存同步文件的访问权限，请重新选择。")
      return false
    }
    bookmarkData = bookmark
    folderName = fileURL.lastPathComponent
    // Force a fresh comparison against whatever is in the folder;
    // the merge rules make this safe for existing data on both
    // sides.
    lastSyncedAt = nil
    persistDefaults()
    syncNow()
    return true
  }

  /// A temporary copy of the current sync envelope, handed to the
  /// system save picker so the user can place it in iCloud Drive.
  func makeExportFile(store: WayJournalStore) -> URL? {
    guard
      let data = try? SyncMerge.encode(
        store: store, modifiedAt: Date(),
        deviceName: UIDevice.current.name)
    else { return nil }
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(Self.fileName)
    do {
      try data.write(to: url, options: .atomic)
      return url
    } catch {
      return nil
    }
  }

  func disable() {
    debounceTask?.cancel()
    bookmarkData = nil
    folderName = nil
    lastSyncedAt = nil
    status = .disabled
    persistDefaults()
  }

  // MARK: Sync

  func localDidSave() {
    lastLocalModifiedAt = Date()
    persistDefaults()
    guard isEnabled else { return }
    debounceTask?.cancel()
    debounceTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(1.5))
      guard !Task.isCancelled else { return }
      self?.syncNow()
    }
  }

  func syncNow() {
    guard isEnabled, let journal else { return }
    if isSyncing {
      rerunRequested = true
      return
    }
    isSyncing = true
    status = .syncing
    defer {
      isSyncing = false
      if rerunRequested {
        rerunRequested = false
        syncNow()
      }
    }

    guard let fileURL = resolveFolderURL() else {
      status = .failed("同步文件无法访问，请重新选择同步文件。")
      return
    }
    let accessing = fileURL.startAccessingSecurityScopedResource()
    defer {
      if accessing {
        fileURL.stopAccessingSecurityScopedResource()
      }
    }
    let fileManager = FileManager.default

    // iCloud placeholder present but content not downloaded yet:
    // ask for the download and never write over it.
    let placeholderURL = fileURL.deletingLastPathComponent()
      .appendingPathComponent(".\(fileURL.lastPathComponent).icloud")
    if !fileManager.fileExists(atPath: fileURL.path),
      fileManager.fileExists(atPath: placeholderURL.path)
    {
      try? fileManager.startDownloadingUbiquitousItem(at: fileURL)
      status = .waitingDownload
      return
    }

    var remote: SyncEnvelope?
    if fileManager.fileExists(atPath: fileURL.path) {
      switch coordinatedRead(fileURL) {
      case .success(let data):
        guard let envelope = SyncMerge.decode(data) else {
          status = .failed("同步文件无法解析，未做任何覆盖。")
          return
        }
        remote = envelope
      case .failure(let message):
        status = .failed(message)
        return
      }
    }

    let lastSynced = lastSyncedAt ?? .distantPast
    let remoteModifiedAt =
      remote.flatMap { ISODate.parse($0.modifiedAt) }
      ?? .distantPast
    let localChanged = lastLocalModifiedAt > lastSynced
    let remoteChanged =
      remote != nil && remoteModifiedAt > lastSynced
    let now = Date()

    if let remote, remoteChanged, !localChanged {
      journal.applySyncedStore(remote.store)
      lastSyncedAt = remoteModifiedAt
      status = .synced(now)
      persistDefaults()
      return
    }

    if let remote, remoteChanged, localChanged {
      let merged = SyncMerge.merge(
        local: journal.store, localModifiedAt: lastLocalModifiedAt,
        remote: remote.store, remoteModifiedAt: remoteModifiedAt)
      journal.applySyncedStore(merged)
      writeEnvelope(store: merged, modifiedAt: now, to: fileURL)
      return
    }

    if remote == nil || localChanged {
      writeEnvelope(store: journal.store, modifiedAt: now, to: fileURL)
      return
    }

    status = .synced(now)
  }

  private func writeEnvelope(
    store: WayJournalStore, modifiedAt: Date, to fileURL: URL
  ) {
    do {
      let data = try SyncMerge.encode(
        store: store, modifiedAt: modifiedAt,
        deviceName: UIDevice.current.name)
      try coordinatedWrite(data, to: fileURL)
      lastSyncedAt = modifiedAt
      lastLocalModifiedAt = modifiedAt
      status = .synced(modifiedAt)
      persistDefaults()
    } catch {
      status = .failed(
        "写入同步文件失败（\(error.localizedDescription)），本地数据不受影响。")
    }
  }

  // MARK: File coordination

  private enum ReadResult {
    case success(Data)
    case failure(String)
  }

  private func coordinatedRead(_ url: URL) -> ReadResult {
    var result: ReadResult = .failure("读取同步文件失败。")
    var coordinationError: NSError?
    NSFileCoordinator().coordinate(
      readingItemAt: url, options: [.withoutChanges],
      error: &coordinationError
    ) { coordinatedURL in
      do {
        result = .success(try Data(contentsOf: coordinatedURL))
      } catch {
        result = .failure(
          "读取同步文件失败（\(error.localizedDescription)），未做任何覆盖。")
      }
    }
    if let coordinationError {
      return .failure(
        "读取同步文件失败（\(coordinationError.localizedDescription)），未做任何覆盖。")
    }
    return result
  }

  private func coordinatedWrite(_ data: Data, to url: URL) throws {
    var writeError: Error?
    var coordinationError: NSError?
    let options: NSFileCoordinator.WritingOptions =
      FileManager.default.fileExists(atPath: url.path)
      ? [.forReplacing] : []
    NSFileCoordinator().coordinate(
      writingItemAt: url, options: options,
      error: &coordinationError
    ) { coordinatedURL in
      do {
        try data.write(to: coordinatedURL, options: [.atomic])
      } catch {
        writeError = error
      }
    }
    if let coordinationError { throw coordinationError }
    if let writeError { throw writeError }
  }

  private func resolveFolderURL() -> URL? {
    guard let bookmarkData else { return nil }
    var isStale = false
    guard
      let url = try? URL(
        resolvingBookmarkData: bookmarkData,
        bookmarkDataIsStale: &isStale)
    else { return nil }
    if isStale {
      let accessing = url.startAccessingSecurityScopedResource()
      if let refreshed = try? url.bookmarkData() {
        self.bookmarkData = refreshed
        persistDefaults()
      }
      if accessing {
        url.stopAccessingSecurityScopedResource()
      }
    }
    return url
  }

  private func persistDefaults() {
    let defaults = UserDefaults.standard
    defaults.set(bookmarkData, forKey: DefaultsKey.bookmark)
    defaults.set(folderName, forKey: DefaultsKey.folderName)
    if let lastSyncedAt {
      defaults.set(
        lastSyncedAt.timeIntervalSince1970,
        forKey: DefaultsKey.lastSyncedAt)
    } else {
      defaults.removeObject(forKey: DefaultsKey.lastSyncedAt)
    }
    defaults.set(
      lastLocalModifiedAt.timeIntervalSince1970,
      forKey: DefaultsKey.lastLocalModifiedAt)
  }
}
