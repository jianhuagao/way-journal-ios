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

  struct Preview: Identifiable {
    let id = UUID()
    let url: URL
    let bytes: Data
    let file: SyncEnvelope
    let bookmark: Data
  }

  private var baseURL: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("way-journal-sync-base.json")
  }

  func inspect(_ url: URL) -> Preview? {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    guard let mark = try? url.bookmarkData() else {
      status = .failed("无法保存授权，请从 iCloud 云盘重新选择。")
      return nil
    }
    guard let (bytes, file) = readFile(url) else { return nil }
    return Preview(url: url, bytes: bytes, file: file, bookmark: mark)
  }

  func connect(_ preview: Preview) {
    debounceTask?.cancel()
    if FileManager.default.fileExists(atPath: baseURL.path) {
      do { try FileManager.default.removeItem(at: baseURL) }
      catch { status = .failed("无法切换同步基线。"); return }
    }
    bookmarkData = preview.bookmark
    folderName = preview.url.lastPathComponent
    lastSyncedAt = nil
    persistDefaults()
    syncNow(expected: preview.bytes)
  }

  private func readFile(_ url: URL) -> (Data, SyncEnvelope)? {
    if let info = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
       info.ubiquitousItemDownloadingStatus == .notDownloaded {
      try? FileManager.default.startDownloadingUbiquitousItem(at: url)
      status = .waitingDownload
      return nil
    }
    switch coordinatedRead(url) {
    case .failure(let message): status = .failed(message); return nil
    case .success(let bytes):
      guard let file = SyncMerge.validatedFile(bytes) else {
        status = .failed("请选择 way-journal-sync.json 同步文件，普通备份请用导入功能。")
        return nil
      }
      return (bytes, file)
    }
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

  func syncNow(expected: Data? = nil) {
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

    guard let (bytes, file) = readFile(fileURL) else { return }
    guard expected == nil || expected == bytes else {
      disable()
      status = .failed("预览后文件已变化，请重新选择。")
      return
    }
    let base = lastSyncedAt == nil ? nil :
      (try? Data(contentsOf: baseURL)).flatMap { SyncMerge.validatedFile($0)?.store }
    do {
      let local = journal.store
      var next = try SyncMerge.reconcile(local: local, remote: file.store, base: base)
      if lastLocalModifiedAt == .distantPast && local.vehicles.count == 1 &&
         local.activeVehicle.trips.isEmpty && local.activeVehicle.fuelRecords.isEmpty {
        next = file.store
      }
      var snapshot = bytes
      if next != file.store {
        snapshot = try SyncMerge.encode(store: next, modifiedAt: Date(), deviceName: UIDevice.current.name)
        try coordinatedWrite(snapshot, to: fileURL, expected: bytes)
      }
      if lastLocalModifiedAt != .distantPast &&
         next.vehicles.contains(where: { $0.settings.id == local.activeVehicleID }) {
        next.activeVehicleID = local.activeVehicleID
      }
      if next != local {
        journal.applySyncedStore(next)
        guard journal.saveError == nil else { status = .failed("本机保存失败，请重试。"); return }
      }
      try snapshot.write(to: baseURL, options: .atomic)
      let now = Date()
      lastSyncedAt = now
      lastLocalModifiedAt = now
      status = .synced(now)
      persistDefaults()
    } catch is SyncMerge.Conflict {
      status = .failed("记录冲突，已保留双方数据。请先导出备份，再核对冲突记录。")
    } catch {
      status = .failed("合并或写入失败，请检查授权和文件版本。\(error.localizedDescription)")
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

  private func coordinatedWrite(_ data: Data, to url: URL, expected: Data) throws {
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
        guard try Data(contentsOf: coordinatedURL) == expected else { throw SyncMerge.Conflict.divergent }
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
