import Foundation

// iCloud Drive folder sync payload and merge rules.
//
// The app is sideloaded with an unsigned IPA, so CloudKit/ubiquity
// entitlements are unavailable. Instead the user picks a folder in
// iCloud Drive and the app keeps one JSON file there; iCloud moves
// the file between devices. This file is the pure, testable part:
// the envelope format and the per-vehicle merge.

struct SyncEnvelope: Codable, Equatable, Sendable {
  var version: Int
  /// ISO-8601 time this envelope was written.
  var modifiedAt: String
  var deviceName: String?
  var store: WayJournalStore

  static let currentVersion = 1
}

enum SyncMerge {
  static func encode(
    store: WayJournalStore, modifiedAt: Date, deviceName: String?
  ) throws -> Data {
    let envelope = SyncEnvelope(
      version: SyncEnvelope.currentVersion,
      modifiedAt: ISODate.string(from: modifiedAt),
      deviceName: deviceName,
      store: store)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
    return try encoder.encode(envelope)
  }

  /// Decode a sync file. A plain exported store JSON (no envelope)
  /// is also accepted and treated as modified at the distant past,
  /// so pointing sync at an old export can never overwrite newer
  /// local data.
  static func decode(_ data: Data) -> SyncEnvelope? {
    if let envelope = try? JSONDecoder().decode(
      SyncEnvelope.self, from: data),
      !envelope.store.vehicles.isEmpty
    {
      return envelope
    }
    if let store = DataNormalization.parseStore(jsonData: data) {
      return SyncEnvelope(
        version: SyncEnvelope.currentVersion,
        modifiedAt: ISODate.string(from: .distantPast),
        deviceName: nil,
        store: store)
    }
    return nil
  }

  /// Merge two stores vehicle by vehicle: for a vehicle present on
  /// both sides the one with the newer `settings.updatedAt` wins;
  /// vehicles present on only one side are kept (deletions do not
  /// propagate). The active vehicle comes from the side whose
  /// envelope is newer.
  static func merge(
    local: WayJournalStore, localModifiedAt: Date,
    remote: WayJournalStore, remoteModifiedAt: Date
  ) -> WayJournalStore {
    var merged: [WayJournalData] = []
    var remoteByID: [String: WayJournalData] = [:]
    for vehicle in remote.vehicles {
      remoteByID[vehicle.settings.id] = vehicle
    }

    for localVehicle in local.vehicles {
      if let remoteVehicle = remoteByID[localVehicle.settings.id] {
        merged.append(
          newerVehicle(localVehicle, remoteVehicle))
        remoteByID.removeValue(forKey: localVehicle.settings.id)
      } else {
        merged.append(localVehicle)
      }
    }
    // Vehicles only the remote side has, in remote order.
    for remoteVehicle in remote.vehicles
    where remoteByID[remoteVehicle.settings.id] != nil {
      merged.append(remoteVehicle)
    }

    guard !merged.isEmpty else { return local }

    let preferredActiveID =
      remoteModifiedAt > localModifiedAt
      ? remote.activeVehicleID : local.activeVehicleID
    let activeID =
      merged.contains { $0.settings.id == preferredActiveID }
      ? preferredActiveID : merged[0].settings.id
    return WayJournalStore(
      activeVehicleID: activeID, vehicles: merged)
  }

  private static func newerVehicle(
    _ lhs: WayJournalData, _ rhs: WayJournalData
  ) -> WayJournalData {
    let lhsTime = ISODate.timeInterval(lhs.settings.updatedAt)
    let rhsTime = ISODate.timeInterval(rhs.settings.updatedAt)
    if rhsTime > lhsTime { return rhs }
    if lhsTime > rhsTime { return lhs }
    // Same timestamp: keep the side with more records, so a tie can
    // never silently drop data.
    let lhsCount = lhs.trips.count + lhs.fuelRecords.count
    let rhsCount = rhs.trips.count + rhs.fuelRecords.count
    return rhsCount > lhsCount ? rhs : lhs
  }
}
