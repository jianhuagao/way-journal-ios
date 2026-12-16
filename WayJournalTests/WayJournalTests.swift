import Foundation
import Testing

@testable import WayJournal

// Mirrors the Linux core test harness (core-tests/main.swift) so CI on
// macOS verifies the same logic with Swift Testing.

private func settings(capacity: Double = 50) -> VehicleSettings {
  VehicleSettings(
    id: "v1", carName: "测试车", tankCapacity: capacity,
    fuelInputPreference: .liters, initialSnapshot: nil,
    createdAt: "2026-01-01T00:00:00.000Z",
    updatedAt: "2026-01-01T00:00:00.000Z")
}

private func date(_ iso: String) -> Date {
  ISODate.parse(iso) ?? Date(timeIntervalSince1970: 0)
}

private let initialTrip = TripRecord(
  id: "t0", date: "2026-01-01T00:00:00.000Z", odometer: 10000,
  fuelRemaining: 35, distance: 0, fuelUsed: 0, pricePerLiterUsed: 8,
  cost: 0, tankFuelCostAfterTrip: 280, fuelConsumption: 0, note: "",
  createdAt: "2026-01-01T00:00:00.000Z")

@Test func initialRecordCalculation() throws {
  let result = try FuelCalculation.calculateTrip(
    date: date("2026-01-02T00:00:00Z"), odometer: 10000,
    fuelRemaining: 35, trips: [], fuelRecords: [],
    settings: settings(), initialTankAveragePrice: 8)
  #expect(result.isInitialRecord)
  #expect(result.tankFuelCostAfterTrip == 280)
}

@Test func initialRecordNeedsPrice() {
  #expect(throws: FuelCalculationError.invalidFuelPrice) {
    try FuelCalculation.calculateTrip(
      date: Date(), odometer: 10000, fuelRemaining: 35, trips: [],
      fuelRecords: [], settings: settings())
  }
}

@Test func normalTripCalculation() throws {
  let result = try FuelCalculation.calculateTrip(
    date: date("2026-01-10T00:00:00Z"), odometer: 10500,
    fuelRemaining: 5, trips: [initialTrip], fuelRecords: [],
    settings: settings())
  #expect(result.distance == 500)
  #expect(result.fuelUsed == 30)
  #expect(result.cost == 240)
  #expect(result.fuelConsumption == 6)
  #expect(result.tankFuelCostAfterTrip == 40)
}

@Test func refuelWeightedAveragePrice() throws {
  let result = try FuelCalculation.calculateTrip(
    date: date("2026-01-10T00:00:00Z"), odometer: 10500,
    fuelRemaining: 25, trips: [initialTrip], fuelRecords: [],
    settings: settings(), refuelAdded: 20, refuelTotalCost: 180)
  #expect(abs(result.pricePerLiterUsed - 460.0 / 55.0) < 1e-9)
  #expect(result.hasFuelBetweenTrips)
}

@Test func calculationErrors() {
  #expect(throws: FuelCalculationError.negativeFuelWithoutRefuel) {
    try FuelCalculation.calculateTrip(
      date: date("2026-01-10T00:00:00Z"), odometer: 10100,
      fuelRemaining: 40, trips: [initialTrip], fuelRecords: [],
      settings: settings())
  }
  #expect(throws: FuelCalculationError.zeroDistanceWithFuelUsed) {
    try FuelCalculation.calculateTrip(
      date: date("2026-01-10T00:00:00Z"), odometer: 10000,
      fuelRemaining: 30, trips: [initialTrip], fuelRecords: [],
      settings: settings())
  }
  #expect(throws: FuelCalculationError.fuelRemainingOutOfRange) {
    try FuelCalculation.calculateTrip(
      date: Date(), odometer: 100, fuelRemaining: 51, trips: [],
      fuelRecords: [], settings: settings())
  }
}

@Test func webFixtureRoundTrip() throws {
  let fixture = """
    {"activeVehicleID":"veh-1","vehicles":[{"settings":{"id":"veh-1",\
    "carName":"家用车","tankCapacity":55,"fuelInputPreference":"percent",\
    "initialSnapshot":null,"createdAt":"2026-05-24T08:00:00.000Z",\
    "updatedAt":"2026-06-01T01:55:08.000Z"},"trips":[],\
    "fuelRecords":[]}]}
    """
  let parsed = try #require(DataNormalization.parseStore(jsonText: fixture))
  #expect(parsed.vehicles[0].settings.carName == "家用车")
  let exported = try JournalJSON.encodeStoreText(parsed)
  #expect(exported.contains("\"initialSnapshot\" : null"))
  #expect(DataNormalization.parseStore(jsonText: exported) == parsed)
}

@Test func normalizationRepairsMalformedData() throws {
  let malformed = """
    {"activeVehicleID":"missing","vehicles":[{"settings":{"id":"v",\
    "carName":42,"tankCapacity":0,"fuelInputPreference":"gallons",\
    "initialSnapshot":{"odometer":5},\
    "createdAt":"2026-01-01T00:00:00.000Z",\
    "updatedAt":"2026-01-01T00:00:00.000Z"},\
    "trips":[{"id":"","date":"x","createdAt":"y"}],\
    "fuelRecords":"nope"}]}
    """
  let repaired = try #require(
    DataNormalization.parseStore(jsonText: malformed))
  #expect(repaired.activeVehicleID == "v")
  #expect(repaired.vehicles[0].settings.carName == "我的汽车")
  #expect(repaired.vehicles[0].settings.tankCapacity == 1)
  #expect(repaired.vehicles[0].trips.isEmpty)
}

@Test func legacySingleVehicleImport() throws {
  let legacy = """
    {"settings":{"id":"old","carName":"旧车","tankCapacity":40,\
    "fuelInputPreference":"liters","initialSnapshot":null,\
    "createdAt":"2026-01-01T00:00:00.000Z",\
    "updatedAt":"2026-01-01T00:00:00.000Z"},"trips":[],"fuelRecords":[]}
    """
  let parsed = try #require(DataNormalization.parseStore(jsonText: legacy))
  #expect(parsed.activeVehicleID == "old")
  #expect(parsed.vehicles.count == 1)
}

@Test func saveTripGeneratesLinkedFuelRecord() throws {
  var data = WayJournalData(
    settings: settings(), trips: [initialTrip], fuelRecords: [])
  let input = StoreOperations.TripInput(
    date: date("2026-01-10T08:00:00Z"), odometer: 10500,
    fuelRemaining: 25, tripConsumption: nil, fuelPreference: .liters,
    refueledDuringTrip: true, refuelAdded: 20, refuelTotalCost: 180)
  data = try StoreOperations.saveTrip(data: data, input: input)
  #expect(data.trips.count == 2)
  #expect(data.fuelRecords.count == 1)
  #expect(data.fuelRecords[0].relatedTripID == data.trips[1].id)
  #expect(data.fuelRecords[0].note == "随行程记录生成")
}

@Test func deleteOnlyLatest() throws {
  var data = WayJournalData(
    settings: settings(), trips: [initialTrip], fuelRecords: [])
  let input = StoreOperations.TripInput(
    date: date("2026-01-10T08:00:00Z"), odometer: 10500,
    fuelRemaining: 5, tripConsumption: nil, fuelPreference: .liters,
    refueledDuringTrip: false, refuelAdded: nil, refuelTotalCost: nil)
  data = try StoreOperations.saveTrip(data: data, input: input)
  #expect(throws: JournalError.self) {
    try StoreOperations.deleteTrip(data: data, tripID: initialTrip.id)
  }
  let next = try StoreOperations.deleteTrip(
    data: data, tripID: data.trips[1].id)
  #expect(next.trips.count == 1)
}

@Test func importClonesAndAppends() throws {
  let store = WayJournalStore.makeInitial()
  let parsed = try #require(
    DataNormalization.parseStore(
      jsonText: """
        {"settings":{"id":"old","carName":"旧车","tankCapacity":40,\
        "fuelInputPreference":"liters","initialSnapshot":null,\
        "createdAt":"2026-01-01T00:00:00.000Z",\
        "updatedAt":"2026-01-01T00:00:00.000Z"},"trips":[],\
        "fuelRecords":[]}
        """))
  let imported = StoreOperations.importVehicles(
    store: store, parsed: parsed)
  #expect(imported.vehicles.count == 2)
  #expect(imported.activeVehicle.settings.carName == "旧车（导入）")
}

@Test func persistenceRoundTripAndBackup() throws {
  let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent("wj-tests-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: directory) }
  let persistence = JournalPersistence(directory: directory)
  #expect(persistence.load().outcome == .freshInstall)

  var store = WayJournalStore.makeInitial()
  store.vehicles[0].settings.carName = "持久化测试"
  try persistence.save(store)
  #expect(persistence.load().store.vehicles[0].settings.carName == "持久化测试")

  store.vehicles[0].settings.carName = "第二版"
  try persistence.save(store)
  try Data("corrupt".utf8).write(to: persistence.storeURL)
  let recovered = persistence.load()
  #expect(recovered.outcome == .recoveredFromBackup)
  #expect(recovered.store.vehicles[0].settings.carName == "持久化测试")
}

@Test func formattersMatchWeb() {
  #expect(Format.kilometers(500) == "500.0 km")
  #expect(Format.fuel(5) == "5.00 L")
  #expect(Format.money(240) == "¥240.00")
  #expect(Format.fuelConsumption(6) == "6.00 L/100km")
  #expect(Format.parseNumber(" 6,5 ") == 6.5)
}

@Test func isoDateFastParser() {
  // Web shape with fractional seconds and Z.
  let web = ISODate.parse("2026-06-01T01:55:08.000Z")
  #expect(web != nil)
  #expect(ISODate.string(from: web!) == "2026-06-01T01:55:08.000Z")
  // Without fractional seconds.
  #expect(
    ISODate.parse("2026-06-01T01:55:08Z")?.timeIntervalSince1970
      == web?.timeIntervalSince1970)
  // Numeric offsets describe the same instant.
  #expect(
    ISODate.parse("2026-06-01T09:55:08.000+08:00")?
      .timeIntervalSince1970 == web?.timeIntervalSince1970)
  #expect(
    ISODate.parse("2026-05-31T20:55:08-05:00")?
      .timeIntervalSince1970 == web?.timeIntervalSince1970)
  // Leap day valid, impossible dates rejected.
  #expect(ISODate.parse("2028-02-29T00:00:00Z") != nil)
  #expect(ISODate.parse("2026-02-30T00:00:00Z") == nil)
  #expect(ISODate.parse("not a date") == nil)
  // Round-trip through string form.
  let date = Date(timeIntervalSince1970: 1_780_000_000.123)
  #expect(
    abs(
      (ISODate.parse(ISODate.string(from: date))?
        .timeIntervalSince1970 ?? 0)
        - date.timeIntervalSince1970) < 0.001)
}

@Test func lifetimeStatsIncludeInitialBaseline() throws {
  let data = try makeInitialData()
  let stats = Statistics.lifetimeStats(data)
  #expect(stats.distance == 10_000)
  #expect(stats.cost == 6_000)
  // 6000 / 8 = 750 historical litres.
  #expect(abs(stats.averageConsumption - 7.5) < 0.001)
  #expect(abs(stats.costPerKm - 0.6) < 0.001)
}

@Test func dateEditingBounds() throws {
  var data = try makeInitialData()
  // A driving trip after the baseline.
  let trip = TripRecord(
    id: "trip-1", date: "2026-02-01T08:00:00.000Z", odometer: 10_100,
    fuelRemaining: 20, distance: 100, fuelUsed: 7,
    pricePerLiterUsed: 8, cost: 56, tankFuelCostAfterTrip: 160,
    fuelConsumption: 7, note: "",
    createdAt: "2026-02-01T08:00:00.000Z")
  data.trips.append(trip)
  let initial = try #require(Statistics.initialTrip(data))

  // Baseline may move arbitrarily far back, but not past the trip.
  let bounds = try #require(
    StoreOperations.tripDateEditBounds(data: data, tripID: initial.id))
  #expect(bounds.lower == nil)
  #expect(bounds.upper == ISODate.parse(trip.date))
  let moved = try StoreOperations.updateTripDate(
    data: data, tripID: initial.id,
    newDate: ISODate.parse("2020-01-01T00:00:00.000Z")!)
  #expect(
    moved.settings.initialSnapshot?.createdAt
      == "2020-01-01T00:00:00.000Z")
  #expect(throws: JournalError.self) {
    try StoreOperations.updateTripDate(
      data: data, tripID: initial.id,
      newDate: ISODate.parse("2026-03-01T00:00:00.000Z")!)
  }

  // A driving trip cannot cross its neighbours.
  #expect(throws: JournalError.self) {
    try StoreOperations.updateTripDate(
      data: data, tripID: trip.id,
      newDate: ISODate.parse("2025-01-01T00:00:00.000Z")!)
  }
}

private func makeInitialData() throws -> WayJournalData {
  var vehicleSettings = settings()
  vehicleSettings.initialSnapshot = InitialVehicleSnapshot(
    odometer: 10_000, fuelRemaining: 35, fuelPercent: 70,
    historicalFuelTotalCost: 6_000, historicalFuelPrice: 8,
    createdAt: "2026-01-01T00:00:00.000Z")
  return WayJournalData(
    settings: vehicleSettings, trips: [initialTrip], fuelRecords: [])
}
