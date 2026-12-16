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
    // Manual formatting: creating an ISO8601DateFormatter per call is
    // orders of magnitude slower than the arithmetic below, and this
    // runs inside sort comparators and view bodies.
    let totalMilliseconds = Int64(
      (date.timeIntervalSince1970 * 1000).rounded())
    let seconds = floorDiv(totalMilliseconds, 1000)
    let milliseconds = totalMilliseconds - seconds * 1000
    let days = floorDiv(seconds, 86_400)
    let daySeconds = seconds - days * 86_400
    let (year, month, day) = civilFromDays(Int(days))
    let hour = daySeconds / 3600
    let minute = (daySeconds % 3600) / 60
    let second = daySeconds % 60
    return String(
      format: "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ",
      year, month, day, Int(hour), Int(minute), Int(second),
      Int(milliseconds))
  }

  static func parse(_ value: String) -> Date? {
    if let fast = parseFast(value) {
      return fast
    }
    // Strings shaped like our ISO dates but invalid (e.g. Feb 30)
    // must stay invalid: ISO8601DateFormatter would leniently roll
    // them over into a different day.
    if looksLikeISODate(value) {
      return nil
    }
    return fallbackParse(value)
  }

  private static func looksLikeISODate(_ value: String) -> Bool {
    let bytes = Array(value.utf8)
    guard bytes.count >= 19 else { return false }
    let digitPositions = [0, 1, 2, 3, 5, 6, 8, 9, 11, 12, 14, 15, 17, 18]
    return bytes[4] == 45 && bytes[7] == 45
      && (bytes[10] == 84 || bytes[10] == 32)
      && bytes[13] == 58 && bytes[16] == 58
      && digitPositions.allSatisfy { bytes[$0] >= 48 && bytes[$0] <= 57 }
  }

  /// Fast path for the shapes the web and this app produce:
  /// `YYYY-MM-DDTHH:MM:SS(.fraction)?(Z|±HH:MM|±HHMM|±HH)?`
  private static func parseFast(_ value: String) -> Date? {
    let bytes = Array(value.utf8)
    guard bytes.count >= 19 else { return nil }

    func number(_ start: Int, _ count: Int) -> Int? {
      var result = 0
      for index in start..<(start + count) {
        let byte = bytes[index]
        guard byte >= 48, byte <= 57 else { return nil }
        result = result * 10 + Int(byte - 48)
      }
      return result
    }

    guard bytes[4] == 45, bytes[7] == 45,
      bytes[10] == 84 || bytes[10] == 32,
      bytes[13] == 58, bytes[16] == 58,
      let year = number(0, 4),
      let month = number(5, 2),
      let day = number(8, 2),
      let hour = number(11, 2),
      let minute = number(14, 2),
      let second = number(17, 2),
      (1...12).contains(month),
      (1...31).contains(day),
      hour <= 23, minute <= 59, second <= 60
    else { return nil }

    var index = 19
    var fraction: Double = 0
    if index < bytes.count, bytes[index] == 46 {
      index += 1
      var digits = 0
      var numerator = 0
      while index < bytes.count, bytes[index] >= 48,
        bytes[index] <= 57
      {
        if digits < 9 {
          numerator = numerator * 10 + Int(bytes[index] - 48)
          digits += 1
        }
        index += 1
      }
      guard digits > 0 else { return nil }
      var scale = 1.0
      for _ in 0..<digits { scale *= 10 }
      fraction = Double(numerator) / scale
    }

    var offsetSeconds = 0
    if index < bytes.count {
      if bytes[index] == 90 || bytes[index] == 122 {
        index += 1
      } else if bytes[index] == 43 || bytes[index] == 45 {
        let sign = bytes[index] == 45 ? -1 : 1
        index += 1
        guard index + 2 <= bytes.count,
          let offsetHour = number(index, 2)
        else { return nil }
        index += 2
        var offsetMinute = 0
        if index < bytes.count, bytes[index] == 58 {
          index += 1
        }
        if index + 2 <= bytes.count,
          let parsedMinute = number(index, 2)
        {
          offsetMinute = parsedMinute
          index += 2
        }
        guard offsetHour <= 23, offsetMinute <= 59 else {
          return nil
        }
        offsetSeconds = sign * (offsetHour * 3600 + offsetMinute * 60)
      } else {
        return nil
      }
    }
    guard index == bytes.count else { return nil }

    let days = daysFromCivil(year: year, month: month, day: day)
    // Reject impossible dates such as Feb 30 by round-tripping.
    let roundTrip = civilFromDays(days)
    guard roundTrip.year == year, roundTrip.month == month,
      roundTrip.day == day
    else { return nil }

    let epoch =
      Double(days) * 86_400
      + Double(hour * 3600 + minute * 60 + second - offsetSeconds)
      + fraction
    return Date(timeIntervalSince1970: epoch)
  }

  private static let fallbackLock = NSLock()
  nonisolated(unsafe) private static let fractionalFormatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [
      .withInternetDateTime, .withFractionalSeconds,
    ]
    return formatter
  }()
  nonisolated(unsafe) private static let plainFormatter: ISO8601DateFormatter = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    return formatter
  }()

  private static func fallbackParse(_ value: String) -> Date? {
    fallbackLock.lock()
    defer { fallbackLock.unlock() }
    return fractionalFormatter.date(from: value)
      ?? plainFormatter.date(from: value)
  }

  private static func floorDiv(_ lhs: Int64, _ rhs: Int64) -> Int64 {
    let quotient = lhs / rhs
    return lhs % rhs != 0 && (lhs < 0) != (rhs < 0)
      ? quotient - 1 : quotient
  }

  /// Howard Hinnant's days-from-civil algorithm (days since 1970-01-01).
  private static func daysFromCivil(
    year: Int, month: Int, day: Int
  ) -> Int {
    let adjustedYear = month <= 2 ? year - 1 : year
    let era =
      (adjustedYear >= 0 ? adjustedYear : adjustedYear - 399) / 400
    let yearOfEra = adjustedYear - era * 400
    let monthPrime = month > 2 ? month - 3 : month + 9
    let dayOfYear = (153 * monthPrime + 2) / 5 + day - 1
    let dayOfEra =
      yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
    return era * 146_097 + dayOfEra - 719_468
  }

  private static func civilFromDays(
    _ days: Int
  ) -> (year: Int, month: Int, day: Int) {
    let shifted = days + 719_468
    let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
    let dayOfEra = shifted - era * 146_097
    let yearOfEra =
      (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524
        - dayOfEra / 146_096) / 365
    let year = yearOfEra + era * 400
    let dayOfYear =
      dayOfEra
      - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
    let monthPrime = (5 * dayOfYear + 2) / 153
    let day = dayOfYear - (153 * monthPrime + 2) / 5 + 1
    let month = monthPrime < 10 ? monthPrime + 3 : monthPrime - 9
    return (month <= 2 ? year + 1 : year, month, day)
  }

  /// Sort/comparison key. Unparseable legacy strings sort as the epoch
  /// rather than trapping; the web's `NaN` comparisons are undefined
  /// behaviour we deliberately do not reproduce.
  static func timeInterval(_ value: String) -> TimeInterval {
    parse(value)?.timeIntervalSince1970 ?? 0
  }
}
