import Foundation

// Port of the web `lib/data-normalization.ts`. Imported or legacy JSON is
// repaired field by field with the same defaults and clamping, so a file
// the web accepts is accepted here with the same result, and vice versa.

enum DataNormalization {
  private static func asRecord(_ value: Any?) -> [String: Any]? {
    value as? [String: Any]
  }

  private static func asString(_ value: Any?, fallback: String = "") -> String {
    (value as? String) ?? fallback
  }

  private static func asOptionalString(_ value: Any?) -> String? {
    value as? String
  }

  private static func asNumber(_ value: Any?, fallback: Double = 0) -> Double {
    guard let value, !isBoolean(value),
      let number = value as? NSNumber
    else {
      return fallback
    }
    let double = number.doubleValue
    return double.isFinite ? double : fallback
  }

  /// JSONSerialization bridges booleans to NSNumber; the web's
  /// `typeof value === "number"` check rejects them, so do the same.
  private static func isBoolean(_ value: Any) -> Bool {
    if value is Bool, !(value is NSNumber) {
      return true
    }
    return String(describing: type(of: value)).contains("Boolean")
  }

  static func normalizeSettings(_ value: Any?) -> VehicleSettings {
    let initial = WayJournalData.makeInitial().settings
    guard let record = asRecord(value) else {
      return initial
    }
    let preference: FuelInputPreference =
      (record["fuelInputPreference"] as? String) == "percent"
      ? .percent : .liters
    return VehicleSettings(
      id: asString(record["id"], fallback: initial.id),
      carName: asString(record["carName"], fallback: initial.carName),
      tankCapacity: max(
        asNumber(
          record["tankCapacity"], fallback: initial.tankCapacity),
        1),
      fuelInputPreference: preference,
      initialSnapshot: normalizeInitialSnapshot(
        record["initialSnapshot"]),
      createdAt: asString(
        record["createdAt"], fallback: initial.createdAt),
      updatedAt: asString(
        record["updatedAt"], fallback: initial.updatedAt)
    )
  }

  static func normalizeInitialSnapshot(
    _ value: Any?
  ) -> InitialVehicleSnapshot? {
    guard let record = asRecord(value) else { return nil }
    let createdAt = asString(record["createdAt"])
    guard !createdAt.isEmpty else { return nil }
    return InitialVehicleSnapshot(
      odometer: asNumber(record["odometer"]),
      fuelRemaining: asNumber(record["fuelRemaining"]),
      fuelPercent: asNumber(record["fuelPercent"]),
      historicalFuelTotalCost: asNumber(
        record["historicalFuelTotalCost"]),
      historicalFuelPrice: asNumber(record["historicalFuelPrice"]),
      createdAt: createdAt
    )
  }

  static func normalizeTrip(_ value: Any?) -> TripRecord? {
    guard let record = asRecord(value) else { return nil }
    let id = asString(record["id"])
    let date = asString(record["date"])
    let createdAt = asString(record["createdAt"])
    guard !id.isEmpty, !date.isEmpty, !createdAt.isEmpty else {
      return nil
    }
    return TripRecord(
      id: id,
      date: date,
      odometer: asNumber(record["odometer"]),
      fuelRemaining: asNumber(record["fuelRemaining"]),
      distance: asNumber(record["distance"]),
      fuelUsed: asNumber(record["fuelUsed"]),
      pricePerLiterUsed: asNumber(record["pricePerLiterUsed"]),
      cost: asNumber(record["cost"]),
      tankFuelCostAfterTrip: asNumber(record["tankFuelCostAfterTrip"]),
      fuelConsumption: asNumber(record["fuelConsumption"]),
      note: asString(record["note"]),
      createdAt: createdAt
    )
  }

  static func normalizeFuelRecord(_ value: Any?) -> FuelRecord? {
    guard let record = asRecord(value) else { return nil }
    let id = asString(record["id"])
    let date = asString(record["date"])
    let createdAt = asString(record["createdAt"])
    guard !id.isEmpty, !date.isEmpty, !createdAt.isEmpty else {
      return nil
    }
    return FuelRecord(
      id: id,
      date: date,
      odometer: asNumber(record["odometer"]),
      fuelAdded: asNumber(record["fuelAdded"]),
      pricePerLiter: asNumber(record["pricePerLiter"]),
      totalCost: asNumber(record["totalCost"]),
      fuelRemainingAfter: asNumber(record["fuelRemainingAfter"]),
      station: asString(record["station"]),
      note: asString(record["note"]),
      relatedTripID: asOptionalString(record["relatedTripID"]),
      createdAt: createdAt
    )
  }

  static func normalizeData(_ value: Any?) -> WayJournalData? {
    guard let record = asRecord(value) else { return nil }
    let trips = (record["trips"] as? [Any] ?? [])
      .compactMap(normalizeTrip)
    let fuelRecords = (record["fuelRecords"] as? [Any] ?? [])
      .compactMap(normalizeFuelRecord)
    return WayJournalData(
      settings: normalizeSettings(record["settings"]),
      trips: trips,
      fuelRecords: fuelRecords
    )
  }

  static func normalizeStore(_ value: Any?) -> WayJournalStore? {
    guard let record = asRecord(value) else { return nil }

    // Legacy single-vehicle shape (no `vehicles` key at all).
    if record["vehicles"] == nil, let legacy = normalizeData(record) {
      return WayJournalStore(
        activeVehicleID: legacy.settings.id, vehicles: [legacy])
    }

    let vehicles = (record["vehicles"] as? [Any] ?? [])
      .compactMap(normalizeData)
    guard let first = vehicles.first else {
      return .makeInitial()
    }
    let activeVehicleID = asString(record["activeVehicleID"])
    let activeExists = vehicles.contains {
      $0.settings.id == activeVehicleID
    }
    return WayJournalStore(
      activeVehicleID: activeExists
        ? activeVehicleID : first.settings.id,
      vehicles: vehicles
    )
  }

  /// Parse JSON text the way the web import does. Returns nil only when
  /// the text is not JSON or the top level is not an object.
  static func parseStore(jsonData: Data) -> WayJournalStore? {
    guard
      let object = try? JSONSerialization.jsonObject(with: jsonData)
    else {
      return nil
    }
    return normalizeStore(object)
  }

  static func parseStore(jsonText: String) -> WayJournalStore? {
    parseStore(jsonData: Data(jsonText.utf8))
  }
}

// MARK: - Export encoding

enum JournalJSON {
  /// Pretty-printed like the web's `JSON.stringify(store, null, 2)`.
  static func encodeStore(_ store: WayJournalStore) throws -> Data {
    try encoder().encode(store)
  }

  static func encodeVehicle(_ vehicle: WayJournalData) throws -> Data {
    try encoder().encode(vehicle)
  }

  static func encodeStoreText(_ store: WayJournalStore) throws -> String {
    String(decoding: try encodeStore(store), as: UTF8.self)
  }

  static func encodeVehicleText(_ vehicle: WayJournalData) throws -> String {
    String(decoding: try encodeVehicle(vehicle), as: UTF8.self)
  }

  private static func encoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
    return encoder
  }
}
