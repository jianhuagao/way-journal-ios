import Foundation

// MARK: - Data model
//
// Field names, types, and declaration order intentionally match the web
// version's `lib/types.ts` so JSON exported by either app imports cleanly
// into the other. Dates stay ISO-8601 strings, exactly as the web stores
// them, to guarantee round-trip fidelity.

enum FuelInputPreference: String, Codable, CaseIterable, Sendable {
  case liters
  case percent

  var title: String {
    switch self {
    case .liters: "升数"
    case .percent: "百分比"
    }
  }

  var fieldTitle: String {
    switch self {
    case .liters: "当前剩余油量"
    case .percent: "当前剩余百分比"
    }
  }

  var unitHint: String {
    switch self {
    case .liters: "L"
    case .percent: "%"
    }
  }
}

struct InitialVehicleSnapshot: Codable, Equatable, Sendable {
  var odometer: Double
  var fuelRemaining: Double
  var fuelPercent: Double
  var historicalFuelTotalCost: Double
  var historicalFuelPrice: Double
  var createdAt: String
}

struct VehicleSettings: Codable, Equatable, Sendable {
  var id: String
  var carName: String
  var tankCapacity: Double
  var fuelInputPreference: FuelInputPreference
  var initialSnapshot: InitialVehicleSnapshot?
  var createdAt: String
  var updatedAt: String

  private enum CodingKeys: String, CodingKey {
    case id, carName, tankCapacity, fuelInputPreference, initialSnapshot
    case createdAt, updatedAt
  }

  init(
    id: String,
    carName: String,
    tankCapacity: Double,
    fuelInputPreference: FuelInputPreference,
    initialSnapshot: InitialVehicleSnapshot?,
    createdAt: String,
    updatedAt: String
  ) {
    self.id = id
    self.carName = carName
    self.tankCapacity = tankCapacity
    self.fuelInputPreference = fuelInputPreference
    self.initialSnapshot = initialSnapshot
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    carName = try container.decode(String.self, forKey: .carName)
    tankCapacity = try container.decode(Double.self, forKey: .tankCapacity)
    fuelInputPreference = try container.decode(
      FuelInputPreference.self, forKey: .fuelInputPreference)
    initialSnapshot = try container.decodeIfPresent(
      InitialVehicleSnapshot.self, forKey: .initialSnapshot)
    createdAt = try container.decode(String.self, forKey: .createdAt)
    updatedAt = try container.decode(String.self, forKey: .updatedAt)
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(carName, forKey: .carName)
    try container.encode(tankCapacity, forKey: .tankCapacity)
    try container.encode(fuelInputPreference, forKey: .fuelInputPreference)
    // The web writes an explicit null; match it.
    if let initialSnapshot {
      try container.encode(initialSnapshot, forKey: .initialSnapshot)
    } else {
      try container.encodeNil(forKey: .initialSnapshot)
    }
    try container.encode(createdAt, forKey: .createdAt)
    try container.encode(updatedAt, forKey: .updatedAt)
  }

  static func makeDefault(now: Date = Date()) -> VehicleSettings {
    let timestamp = ISODate.string(from: now)
    return VehicleSettings(
      id: UUID().uuidString.lowercased(),
      carName: "我的汽车",
      tankCapacity: 50,
      fuelInputPreference: .liters,
      initialSnapshot: nil,
      createdAt: timestamp,
      updatedAt: timestamp
    )
  }
}

struct TripRecord: Codable, Equatable, Identifiable, Sendable {
  var id: String
  var date: String
  var odometer: Double
  var fuelRemaining: Double
  var distance: Double
  var fuelUsed: Double
  var pricePerLiterUsed: Double
  var cost: Double
  var tankFuelCostAfterTrip: Double
  var fuelConsumption: Double
  var note: String
  var createdAt: String
}

struct FuelRecord: Codable, Equatable, Identifiable, Sendable {
  var id: String
  var date: String
  var odometer: Double
  var fuelAdded: Double
  var pricePerLiter: Double
  var totalCost: Double
  var fuelRemainingAfter: Double
  var station: String
  var note: String
  var relatedTripID: String?
  var createdAt: String

  private enum CodingKeys: String, CodingKey {
    case id, date, odometer, fuelAdded, pricePerLiter, totalCost
    case fuelRemainingAfter, station, note, relatedTripID, createdAt
  }

  init(
    id: String,
    date: String,
    odometer: Double,
    fuelAdded: Double,
    pricePerLiter: Double,
    totalCost: Double,
    fuelRemainingAfter: Double,
    station: String,
    note: String,
    relatedTripID: String?,
    createdAt: String
  ) {
    self.id = id
    self.date = date
    self.odometer = odometer
    self.fuelAdded = fuelAdded
    self.pricePerLiter = pricePerLiter
    self.totalCost = totalCost
    self.fuelRemainingAfter = fuelRemainingAfter
    self.station = station
    self.note = note
    self.relatedTripID = relatedTripID
    self.createdAt = createdAt
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    date = try container.decode(String.self, forKey: .date)
    odometer = try container.decode(Double.self, forKey: .odometer)
    fuelAdded = try container.decode(Double.self, forKey: .fuelAdded)
    pricePerLiter = try container.decode(Double.self, forKey: .pricePerLiter)
    totalCost = try container.decode(Double.self, forKey: .totalCost)
    fuelRemainingAfter = try container.decode(
      Double.self, forKey: .fuelRemainingAfter)
    station = try container.decode(String.self, forKey: .station)
    note = try container.decode(String.self, forKey: .note)
    relatedTripID = try container.decodeIfPresent(
      String.self, forKey: .relatedTripID)
    createdAt = try container.decode(String.self, forKey: .createdAt)
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(date, forKey: .date)
    try container.encode(odometer, forKey: .odometer)
    try container.encode(fuelAdded, forKey: .fuelAdded)
    try container.encode(pricePerLiter, forKey: .pricePerLiter)
    try container.encode(totalCost, forKey: .totalCost)
    try container.encode(fuelRemainingAfter, forKey: .fuelRemainingAfter)
    try container.encode(station, forKey: .station)
    try container.encode(note, forKey: .note)
    if let relatedTripID {
      try container.encode(relatedTripID, forKey: .relatedTripID)
    } else {
      try container.encodeNil(forKey: .relatedTripID)
    }
    try container.encode(createdAt, forKey: .createdAt)
  }
}

struct WayJournalData: Codable, Equatable, Sendable {
  var settings: VehicleSettings
  var trips: [TripRecord]
  var fuelRecords: [FuelRecord]

  static func makeInitial(now: Date = Date()) -> WayJournalData {
    WayJournalData(
      settings: .makeDefault(now: now), trips: [], fuelRecords: [])
  }
}

struct WayJournalStore: Codable, Equatable, Sendable {
  var activeVehicleID: String
  var vehicles: [WayJournalData]

  static func makeInitial(now: Date = Date()) -> WayJournalStore {
    let vehicle = WayJournalData.makeInitial(now: now)
    return WayJournalStore(
      activeVehicleID: vehicle.settings.id, vehicles: [vehicle])
  }

  /// Mirrors the web `activeVehicle` helper: fall back to the first
  /// vehicle, then to a fresh default vehicle.
  var activeVehicle: WayJournalData {
    vehicles.first { $0.settings.id == activeVehicleID }
      ?? vehicles.first
      ?? .makeInitial()
  }
}

struct TripCalculationResult: Equatable, Sendable {
  var distance: Double
  var fuelUsed: Double
  var pricePerLiterUsed: Double
  var cost: Double
  var tankFuelCostAfterTrip: Double
  var fuelConsumption: Double
  var isInitialRecord: Bool
  var hasFuelBetweenTrips: Bool
}

// MARK: - ISO-8601 dates

/// The web stores `Date.toISOString()` values such as
/// `2026-06-01T01:55:08.000Z`. Parsing accepts that shape with or without
/// fractional seconds and with numeric offsets, which is what imported
/// files may contain.
enum ISODate {
  static func string(from date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    return formatter.string(from: date)
  }

  static func parse(_ value: String) -> Date? {
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = fractional.date(from: value) {
      return date
    }
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    return plain.date(from: value)
  }

  /// Sort/comparison key. Unparseable legacy strings sort as the epoch
  /// rather than trapping; the web's `NaN` comparisons are undefined
  /// behaviour we deliberately do not reproduce.
  static func timeInterval(_ value: String) -> TimeInterval {
    parse(value)?.timeIntervalSince1970 ?? 0
  }
}
