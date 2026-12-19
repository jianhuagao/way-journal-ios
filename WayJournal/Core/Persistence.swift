import Foundation

// Local-only JSON persistence. The store lives in Application Support;
// every save keeps the previous file as a backup, and a corrupt main
// file falls back to that backup instead of losing data.

struct JournalPersistence: Sendable {
  var directory: URL

  static func applicationSupport() -> JournalPersistence {
    let base =
      FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask
      ).first ?? FileManager.default.temporaryDirectory
    return JournalPersistence(
      directory: base.appendingPathComponent(
        "WayJournal", isDirectory: true))
  }

  var storeURL: URL {
    directory.appendingPathComponent("store.json")
  }

  var backupURL: URL {
    directory.appendingPathComponent("store.backup.json")
  }

  var preSyncBackupURL: URL {
    directory.appendingPathComponent("store.pre-sync-backup.json")
  }

  /// Snapshot the current local store before a sync pull/merge
  /// replaces it, so sync can never be the thing that loses data.
  func savePreSyncBackup(_ store: WayJournalStore) {
    guard let data = try? JournalJSON.encodeStore(store) else {
      return
    }
    try? FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true)
    try? data.write(to: preSyncBackupURL, options: [.atomic])
  }

  enum LoadOutcome: Equatable, Sendable {
    case loaded
    case freshInstall
    case recoveredFromBackup
    case recoveredEmptyAfterCorruption
  }

  struct LoadResult: Sendable {
    var store: WayJournalStore
    var outcome: LoadOutcome
  }

  func load() -> LoadResult {
    let fileManager = FileManager.default
    guard fileManager.fileExists(atPath: storeURL.path) else {
      if let backup = readStore(at: backupURL) {
        return LoadResult(
          store: backup, outcome: .recoveredFromBackup)
      }
      return LoadResult(store: .makeInitial(), outcome: .freshInstall)
    }
    if let store = readStore(at: storeURL) {
      return LoadResult(store: store, outcome: .loaded)
    }
    // Main file is unreadable: preserve it for manual recovery,
    // then fall back to the backup, then to an empty store.
    preserveCorruptFile()
    if let backup = readStore(at: backupURL) {
      return LoadResult(store: backup, outcome: .recoveredFromBackup)
    }
    return LoadResult(
      store: .makeInitial(),
      outcome: .recoveredEmptyAfterCorruption)
  }

  func save(_ store: WayJournalStore) throws {
    let fileManager = FileManager.default
    try fileManager.createDirectory(
      at: directory, withIntermediateDirectories: true)
    let data = try JournalJSON.encodeStore(store)
    // Atomic writes keep the last valid backup intact if copying fails.
    if let previous = try? Data(contentsOf: storeURL),
      DataNormalization.parseStore(jsonData: previous) != nil
    {
      try previous.write(to: backupURL, options: .atomic)
    }
    try data.write(to: storeURL, options: .atomic)
  }

  private func readStore(at url: URL) -> WayJournalStore? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return DataNormalization.parseStore(jsonData: data)
  }

  private func preserveCorruptFile() {
    let stamp = Int(Date().timeIntervalSince1970)
    let destination = directory.appendingPathComponent(
      "store.corrupt-\(stamp).json")
    try? FileManager.default.copyItem(at: storeURL, to: destination)
  }
}
