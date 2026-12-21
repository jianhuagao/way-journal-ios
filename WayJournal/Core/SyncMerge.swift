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

extension SyncMerge {
  enum Conflict: Error { case divergent }

  // The last shared snapshot is the base. An ID missing on one side
  // means deletion only when that ID existed at the last successful sync.
  static func reconcile(local: WayJournalStore, remote: WayJournalStore,
                        base: WayJournalStore?) throws -> WayJournalStore {
    var result = remote
    for mine in local.vehicles {
      guard let i = result.vehicles.firstIndex(where: { $0.settings.id == mine.settings.id }) else {
        result.vehicles.append(mine)
        continue
      }
      let theirs = result.vehicles[i]
      let old = base?.vehicles.first { $0.settings.id == mine.settings.id }
      if mine == theirs || mine == old { continue }
      if theirs == old { result.vehicles[i] = mine; continue }
      var merged = newerVehicle(mine, theirs)
      if let old {
        merged.settings.carName = try resolve(mine.settings.carName, theirs.settings.carName, old.settings.carName)
        merged.settings.initialSnapshot = try resolve(mine.settings.initialSnapshot, theirs.settings.initialSnapshot, old.settings.initialSnapshot)
      } else if mine.settings.initialSnapshot != theirs.settings.initialSnapshot {
        throw Conflict.divergent
      }
      guard mine.settings.tankCapacity == theirs.settings.tankCapacity else { throw Conflict.divergent }
      merged.trips = try combine(mine.trips, theirs.trips, old?.trips ?? [])
      merged.fuelRecords = try combine(mine.fuelRecords, theirs.fuelRecords, old?.fuelRecords ?? [])
      let ids = Set(merged.trips.map(\.id))
      guard merged.fuelRecords.allSatisfy({ $0.relatedTripID.map(ids.contains) ?? true }) else {
        throw Conflict.divergent
      }
      let ordered = Recalculation.timelineTrips(merged)
      if let first = ordered.first {
        merged = try Recalculation.recalculate(data: merged, fromTripID: first.id)
      }
      result.vehicles[i] = merged
    }
    return result
  }

  private static func resolve<T: Equatable>(_ a: T, _ b: T, _ old: T) throws -> T {
    if a == b || b == old { return a }
    if a == old { return b }
    throw Conflict.divergent
  }

  private static func combine<T: Identifiable & Equatable>(
    _ mine: [T], _ theirs: [T], _ old: [T]
  ) throws -> [T] {
    func map(_ rows: [T]) throws -> [T.ID: T] {
      var result: [T.ID: T] = [:]
      for row in rows {
        guard result.updateValue(row, forKey: row.id) == nil else { throw Conflict.divergent }
      }
      return result
    }
    let a = try map(mine), b = try map(theirs), c = try map(old)
    let keys = theirs.map(\.id) + mine.map(\.id).filter { b[$0] == nil }
    return try keys.compactMap { try resolve(a[$0], b[$0], c[$0]) }
  }

  static func validatedFile(_ bytes: Data) -> SyncEnvelope? {
    guard let file = try? JSONDecoder().decode(SyncEnvelope.self, from: bytes),
      file.version == SyncEnvelope.currentVersion, ISODate.parse(file.modifiedAt) != nil,
      file.store.vehicles.contains(where: { $0.settings.id == file.store.activeVehicleID }),
      Set(file.store.vehicles.map(\.settings.id)).count == file.store.vehicles.count,
      file.store.vehicles.allSatisfy({ vehicle in
        vehicle.settings.tankCapacity > 0 &&
        Set(vehicle.trips.map(\.id)).count == vehicle.trips.count &&
        Set(vehicle.fuelRecords.map(\.id)).count == vehicle.fuelRecords.count
      }) else { return nil }
    return file
  }
}
