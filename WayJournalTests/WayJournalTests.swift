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
  // The baseline trip is only recognised (and protected from
  // deletion while other trips exist) when settings carry the
  // matching initial snapshot, as makeInitialData provides.
  var data = try makeInitialData()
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

// MARK: - Arbitrary edit/delete with suffix recalculation

private func makeChainData() throws -> WayJournalData {
  var data = try makeInitialData()
  // t1: 500 km, used 30 L. t2: refuel 30 L, used 25 L.
  // t3: 500 km, used 5 L.
  data = try StoreOperations.saveTrip(
    data: data,
    input: .init(
      date: date("2026-01-10T08:00:00Z"), odometer: 10_500,
      fuelRemaining: 5, tripConsumption: nil,
      fuelPreference: .liters, refueledDuringTrip: false,
      refuelAdded: nil, refuelTotalCost: nil))
  data = try StoreOperations.saveTrip(
    data: data,
    input: .init(
      date: date("2026-01-20T08:00:00Z"), odometer: 11_000,
      fuelRemaining: 10, tripConsumption: nil,
      fuelPreference: .liters, refueledDuringTrip: true,
      refuelAdded: 30, refuelTotalCost: 270))
  data = try StoreOperations.saveTrip(
    data: data,
    input: .init(
      date: date("2026-01-30T08:00:00Z"), odometer: 11_500,
      fuelRemaining: 5, tripConsumption: nil,
      fuelPreference: .liters, refueledDuringTrip: false,
      refuelAdded: nil, refuelTotalCost: nil))
  return data
}

@Test func editMiddleTripRecalculatesSuffixOnly() throws {
  let data = try makeChainData()
  let ordered = Recalculation.timelineTrips(data)
  let baselineBefore = ordered[0]
  let t3Before = ordered[3]

  // t1 remaining fuel 5 -> 15: t1 used 20, t2 used 35.
  let edited = try StoreOperations.editTrip(
    data: data, tripID: ordered[1].id,
    input: .init(
      date: date("2026-01-10T08:00:00Z"), odometer: 10_500,
      fuelRemaining: 15, tripConsumption: nil,
      fuelPreference: .liters, refueledDuringTrip: false,
      refuelAdded: nil, refuelTotalCost: nil))
  let after = Recalculation.timelineTrips(edited)
  #expect(after[0] == baselineBefore)
  #expect(abs(after[1].fuelUsed - 20) < 0.001)
  #expect(abs(after[1].distance - 500) < 0.001)
  #expect(abs(after[2].fuelUsed - 35) < 0.001)
  // t3 distance/fuel unchanged; only its price basis moved.
  #expect(after[3].distance == t3Before.distance)
  #expect(after[3].fuelUsed == t3Before.fuelUsed)
  #expect(after[3].cost != t3Before.cost)
}

@Test func deleteMiddleTripRecalculatesSuffix() throws {
  let data = try makeChainData()
  let ordered = Recalculation.timelineTrips(data)
  let deleted = try StoreOperations.deleteTrip(
    data: data, tripID: ordered[1].id)
  let after = Recalculation.timelineTrips(deleted)
  #expect(after.count == 3)
  #expect(after[0] == ordered[0])
  // t2 now spans from the baseline: 1000 km, 35 + 30 - 10 = 55 L.
  #expect(abs(after[1].distance - 1000) < 0.001)
  #expect(abs(after[1].fuelUsed - 55) < 0.001)
}

@Test func editCausingLaterNegativeFuelIsRefusedAtomically() throws {
  var data = try makeInitialData()
  data = try StoreOperations.saveTrip(
    data: data,
    input: .init(
      date: date("2026-01-10T08:00:00Z"), odometer: 10_500,
      fuelRemaining: 20, tripConsumption: nil,
      fuelPreference: .liters, refueledDuringTrip: false,
      refuelAdded: nil, refuelTotalCost: nil))
  data = try StoreOperations.saveTrip(
    data: data,
    input: .init(
      date: date("2026-01-20T08:00:00Z"), odometer: 11_000,
      fuelRemaining: 18, tripConsumption: nil,
      fuelPreference: .liters, refueledDuringTrip: false,
      refuelAdded: nil, refuelTotalCost: nil))
  let ordered = Recalculation.timelineTrips(data)
  // Lowering t1 remaining fuel to 10 makes t2 fuelUsed negative.
  do {
    _ = try StoreOperations.editTrip(
      data: data, tripID: ordered[1].id,
      input: .init(
        date: date("2026-01-10T08:00:00Z"), odometer: 10_500,
        fuelRemaining: 10, tripConsumption: nil,
        fuelPreference: .liters, refueledDuringTrip: false,
        refuelAdded: nil, refuelTotalCost: nil))
    Issue.record("edit should have been refused")
  } catch let error as JournalError {
    #expect(error.message.contains("重算失败"))
    #expect(error.message.contains("2026-01-20"))
  }
}

@Test func editStandaloneFuelRecalculatesLaterTripPrice() throws {
  var data = try makeInitialData()
  data = try StoreOperations.saveTrip(
    data: data,
    input: .init(
      date: date("2026-01-10T08:00:00Z"), odometer: 10_500,
      fuelRemaining: 25, tripConsumption: nil,
      fuelPreference: .liters, refueledDuringTrip: false,
      refuelAdded: nil, refuelTotalCost: nil))
  // Insert a standalone refuel before t1; t1 reprices immediately.
  data = try StoreOperations.saveFuelRecord(
    data: data,
    input: .init(
      date: date("2026-01-05T08:00:00Z"), odometer: 10_200,
      fuelAdded: 20, totalCost: 180, fuelRemainingAfter: 45,
      station: "中石化"))
  var t1 = Recalculation.timelineTrips(data)[1]
  #expect(abs(t1.fuelUsed - 30) < 0.001)
  #expect(abs(t1.cost - 30.0 * 460.0 / 55.0) < 0.001)

  let recordID = try #require(data.fuelRecords.first?.id)
  data = try StoreOperations.saveFuelRecord(
    data: data,
    input: .init(
      date: date("2026-01-05T08:00:00Z"), odometer: 10_200,
      fuelAdded: 20, totalCost: 360, fuelRemainingAfter: 45,
      station: "中石化"),
    editingRecordID: recordID)
  t1 = Recalculation.timelineTrips(data)[1]
  #expect(abs(t1.cost - 30.0 * 640.0 / 55.0) < 0.001)

  // Linked records refuse standalone edit/delete.
  let chain = try makeChainData()
  let linked = try #require(
    chain.fuelRecords.first { $0.relatedTripID != nil })
  #expect(throws: JournalError.self) {
    try StoreOperations.deleteFuelRecord(
      data: chain, recordID: linked.id)
  }
}

// MARK: - Sync merge

@Test func syncMergeKeepsNewerAndSingleSideVehicles() throws {
  func vehicle(
    id: String, name: String, updatedAt: String
  ) -> WayJournalData {
    WayJournalData(
      settings: VehicleSettings(
        id: id, carName: name, tankCapacity: 50,
        fuelInputPreference: .liters, initialSnapshot: nil,
        createdAt: "2026-01-01T00:00:00.000Z",
        updatedAt: updatedAt),
      trips: [], fuelRecords: [])
  }
  let local = WayJournalStore(
    activeVehicleID: "a",
    vehicles: [
      vehicle(
        id: "a", name: "本地A",
        updatedAt: "2026-01-02T00:00:00.000Z"),
      vehicle(
        id: "b", name: "只有本地",
        updatedAt: "2026-01-02T00:00:00.000Z"),
    ])
  let remote = WayJournalStore(
    activeVehicleID: "c",
    vehicles: [
      vehicle(
        id: "a", name: "远端A",
        updatedAt: "2026-01-03T00:00:00.000Z"),
      vehicle(
        id: "c", name: "只有远端",
        updatedAt: "2026-01-03T00:00:00.000Z"),
    ])
  let merged = SyncMerge.merge(
    local: local,
    localModifiedAt: date("2026-01-02T00:00:00Z"),
    remote: remote,
    remoteModifiedAt: date("2026-01-03T00:00:00Z"))
  #expect(merged.vehicles.count == 3)
  #expect(
    merged.vehicles.first { $0.settings.id == "a" }?
      .settings.carName == "远端A")
  #expect(merged.vehicles.contains { $0.settings.id == "b" })
  #expect(merged.vehicles.contains { $0.settings.id == "c" })
  // Newer envelope decides the active vehicle.
  #expect(merged.activeVehicleID == "c")

  // Envelope round-trip, and plain store JSON still decodes.
  let encoded = try SyncMerge.encode(
    store: merged,
    modifiedAt: date("2026-01-04T00:00:00Z"),
    deviceName: "iPhone")
  let decoded = try #require(SyncMerge.decode(encoded))
  #expect(decoded.store == merged)
  #expect(decoded.deviceName == "iPhone")
  let plain = try JournalJSON.encodeStore(merged)
  #expect(SyncMerge.decode(plain)?.store == merged)
}

private func drive(_ km: Double, _ liters: Double, _ price: Double) -> TripRecord {
  var trip = initialTrip
  trip.id = UUID().uuidString
  trip.distance = km
  trip.fuelUsed = liters
  trip.cost = liters * price
  trip.pricePerLiterUsed = price
  trip.fuelConsumption = liters * 100 / km
  return trip
}

@Test func costChangeSeparatesPriceAndConsumption() throws {
  let first = (0..<3).map { _ in drive(100, 8, 7) }
  let last = (0..<3).map { _ in drive(100, 9, 8) }
  let change = try #require(RunningCostChange(ascending: first + last))
  #expect(abs(change.consumptionEffect - 7.5) < 0.0001)
  #expect(abs(change.priceEffect - 8.5) < 0.0001)
  #expect(RunningCostChange(ascending: first + last.dropLast()) == nil)
  #expect(RunningCostChange(ascending: first + Array(repeating: drive(2, 1, 7), count: 3)) == nil)
}

@Test func rangeUsesCombinedMileageAndStandaloneRefill() {
  var short = drive(1, 0.5, 8)
  short.date = "2026-01-02T00:00:00Z"
  short.odometer += 1
  var data = WayJournalData(settings: settings(), trips: [drive(99, 9.5, 8), short], fuelRecords: [])
  let before = DashboardFigures.compute(data: data)
  #expect(before.estimatedRange == 350)
  let time = "2026-01-03T00:00:00Z"
  data.fuelRecords = [FuelRecord(
    id: "f", date: time, odometer: 10002, fuelAdded: 10, pricePerLiter: 7,
    totalCost: 70, fuelRemainingAfter: 44, station: "", note: "",
    relatedTripID: nil, createdAt: time)]
  let after = DashboardFigures.compute(data: data)
  #expect(abs(after.estimatedRange - 440) < 0.001)
  #expect(after.estimatedRefillCost == 42)
  #expect(after.currentOdometer == 10002)
  data.fuelRecords[0].relatedTripID = short.id
  #expect(DashboardFigures.compute(data: data).estimatedRange == 350)
}

@Test func previousMonthStopsAtMatchingDay() {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(secondsFromGMT: 0)!
  var later = initialTrip
  later.date = "2026-01-06T00:00:00Z"
  let matched = Statistics.monthToDateComparison(
    [initialTrip, later], now: date("2026-02-05T10:00:00Z"), calendar: calendar)
  #expect(matched == [initialTrip])
}

private func datedDrive(_ iso: String, km: Double, liters: Double) -> TripRecord {
  var record = drive(km, liters, 8)
  record.date = iso
  return record
}

private var gmtCalendar: Calendar {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(secondsFromGMT: 0)!
  return calendar
}

@Test func ticketArchiveUsesWeightedTotalsAndLocalCalendar() throws {
  let a = datedDrive("2025-12-31T23:58:00Z", km: 100, liters: 8)
  let b = datedDrive("2026-01-01T07:00:00Z", km: 30, liters: 3)
  let c = datedDrive("2026-02-02T21:00:00Z", km: 70, liters: 5)
  let data = WayJournalData(settings: settings(), trips: [c, initialTrip, a, b], fuelRecords: [])
  let book = TicketBook(data: data, calendar: gmtCalendar)
  #expect(book.trips.map(\.id) == [c.id, b.id, a.id])
  #expect(book.trips.map(\.serial) == ["0003", "0002", "0001"])
  #expect(book.trips.map(\.scene) == [.moon, .dawn, .aurora])
  #expect(book.months.map(\.serial) == ["2026.02", "2026.01", "2025.12"])
  #expect(book.years.count == 2)
  let year = try #require(book.years.first)
  #expect(year.stats.averageConsumption == 8)
  #expect(year.stats.cost == 64)
  #expect(year.highlights.count == 2)
  var east = gmtCalendar
  east.timeZone = TimeZone(secondsFromGMT: 28800)!
  let local = TicketBook(data: data, calendar: east)
  #expect(local.years.count == 1)
  #expect(local.months.last?.stats.count == 2)
}

@Test func ticketStampsFollowLedgerIncludingEditsAndDeletions() {
  let a = datedDrive("2026-06-01T10:00:00Z", km: 950, liters: 76)
  let b = datedDrive("2026-06-02T10:00:00Z", km: 50, liters: 3)
  let c = datedDrive("2026-06-03T10:00:00Z", km: 1, liters: 0.01)
  var data = WayJournalData(settings: settings(), trips: [initialTrip, a, b, c], fuelRecords: [])
  let book = TicketBook(data: data, calendar: gmtCalendar)
  #expect(book.trips.map(\.stamp) == [.scenic, .milestone, .scenic])
  #expect(book.trips[1].highlights.count == 2)
  data.trips[1].distance = 940
  #expect(TicketBook(data: data).trips[1].stamp == .best)
  data.trips.remove(at: 2)
  let updated = TicketBook(data: data, includePeriods: false)
  #expect(updated.trips.count == 2)
  #expect(updated.trips.first?.serial == "0002")
  #expect(updated.months.isEmpty)
  data.trips = [initialTrip]
  #expect(TicketBook(data: data).trips.isEmpty)
}

@Test func seasonalPrintsFollowEntriesAndPeriods() {
  let samples: [(String, RoadScene)] = [
    ("01-08T10", .snow), ("03-08T11", .sakura), ("05-08T12", .bamboo),
    ("07-08T09", .lavender), ("09-08T17", .dunes), ("12-15T20", .aurora)
  ]
  let records = samples.enumerated().map { index, sample in
    datedDrive("2026-\(sample.0):15:00Z", km: index == 2 ? 250 : 120, liters: 10)
  }
  let data = WayJournalData(settings: settings(), trips: records, fuelRecords: [])
  let book = TicketBook(data: data, calendar: gmtCalendar)
  let prints = samples.reversed().map { $0.1 }
  #expect(book.trips.map(\.scene) == prints)
  #expect(book.months.map(\.scene) == prints)
  #expect(book.years.first?.scene == .bamboo)
  let quick = TicketBook(data: data, calendar: gmtCalendar, includePeriods: false)
  #expect(quick.trips.map(\.scene) == prints)
  for ticket in book.trips {
    #expect(RoadScene.entry(for: ticket.last.date, calendar: gmtCalendar) == ticket.scene)
  }
  #expect(RoadScene.entry(for: "invalid") == .coast)
}

@Test func seasonalCovers() {
  let samples: [(String, RoadScene)] = [
    ("01-08T22", .aurora), ("02-08T10", .snow), ("03-08T11", .sakura),
    ("05-08T12", .bamboo), ("07-08T09", .lavender), ("08-08T17", .dunes)
  ]
  for (time, expected) in samples {
    #expect(RoadScene.cover(at: date("2026-\(time):00:00Z"), calendar: gmtCalendar) == expected)
  }
  #expect(Set(RoadScene.allCases.filter { $0.isNight }) == [.moon, .aurora])
}

@Test func journalCoverBoundaries() {
  let samples = [("04", RoadScene.moon), ("05", .dawn), ("09", .pass), ("16", .coast), ("19", .moon)]
  for (hour, cover) in samples {
    #expect(RoadScene.cover(at: date("2026-10-08T\(hour):00:00Z"), calendar: gmtCalendar) == cover)
  }
}

#if os(iOS)
import SwiftUI
import UIKit

@MainActor
@Test func bundledPrintsAndTicketRendering() throws {
  for name in RoadScene.allCases.map(\.rawValue) + ["Etching"] {
    #expect(UIImage(named: name) != nil)
  }
  #expect(Bundle.main.url(forResource: "Feed", withExtension: "wav") != nil)
  let records = (1...12).map { month in
    datedDrive(String(format: "2026-%02d-08T12:00:00Z", month), km: 46, liters: 3.4)
  }
  let book = TicketBook(data: WayJournalData(settings: settings(), trips: records, fuelRecords: []))
  for ticket in [book.trips.first, book.months.first, book.years.first] {
    let receipt = try #require(ticket)
    var sample = receipt
    sample.vehicleName = "青山 Audi A4L · 2026"
    sample.last.note = "纪念这一程"
    let exported = try #require(ReceiptExport.image(sample, includeNote: true))
    #expect(exported.cgImage?.width == 1194)
    #expect(exported.pngData() != nil)
    #expect(Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription") != nil)
    let paper = TicketPaper(ticket: receipt, stamped: true, includeNote: false)
      .frame(width: 354)
    let renderer = ImageRenderer(content: paper)
    renderer.scale = 3
    let image = try #require(renderer.uiImage)
    #expect(image.size.width == 354)
    #expect(image.size.height > 420)
    #expect(image.pngData() != nil)
  }
}
#endif

@Test func threeWaySyncKeepsIndependentChangesAndDetectsConflict() throws {
  let car = WayJournalData(settings: settings(), trips: [initialTrip], fuelRecords: [])
  let base = WayJournalStore(activeVehicleID: car.settings.id, vehicles: [car])
  var mine = base
  var other = base
  mine.vehicles[0].trips[0].note = "本机"
  other.vehicles[0].settings.carName = "青山"
  let merged = try SyncMerge.reconcile(local: mine, remote: other, base: base)
  #expect(merged.activeVehicle.settings.carName == "青山")
  #expect(merged.activeVehicle.trips.first?.note == "本机")
  other.vehicles[0].trips[0].note = "另一台"
  #expect(throws: SyncMerge.Conflict.self) {
    try SyncMerge.reconcile(local: mine, remote: other, base: base)
  }
  other.vehicles[0].trips = []
  let deleted = try SyncMerge.reconcile(local: base, remote: other, base: base)
  #expect(deleted.activeVehicle.trips.isEmpty)
  let bytes = try SyncMerge.encode(store: mine, modifiedAt: Date(), deviceName: nil)
  #expect(SyncMerge.validatedFile(bytes)?.store == mine)
  #expect(SyncMerge.validatedFile(try JSONEncoder().encode(mine)) == nil)
}
