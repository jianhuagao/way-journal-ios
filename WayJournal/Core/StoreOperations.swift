import Foundation

// Pure store mutations, mirroring the web component's handlers. Every
// operation takes a value and returns a new value, so the UI layer stays
// thin and all rules are testable without SwiftUI.

enum JournalError: Error, Equatable, Sendable {
  case calculation(FuelCalculationError)
  case message(String)

  var message: String {
    switch self {
    case .calculation(let error): error.message
    case .message(let text): text
    }
  }
}

enum StoreOperations {
  static let deleteLatestOnlyMessage =
    "当前版本只允许删除最新记录，避免历史记录变更后油量、油费和平均油价没有重算。"

  // MARK: Vehicles

  static func updateActiveVehicle(
    store: WayJournalStore, nextData: WayJournalData
  ) -> WayJournalStore {
    var vehicles = store.vehicles
    if let index = vehicles.firstIndex(where: {
      $0.settings.id == nextData.settings.id
    }) {
      vehicles[index] = nextData
    } else {
      vehicles.append(nextData)
    }
    return WayJournalStore(
      activeVehicleID: nextData.settings.id, vehicles: vehicles)
  }

  static func replacingVehicle(
    store: WayJournalStore, nextData: WayJournalData
  ) -> WayJournalStore {
    var next = store
    if let index = next.vehicles.firstIndex(where: {
      $0.settings.id == nextData.settings.id
    }) {
      next.vehicles[index] = nextData
    }
    return next
  }

  /// Clone with fresh IDs everywhere; related-trip links are remapped,
  /// dangling links become null. Same as the web `cloneVehicle`.
  static func cloneVehicle(
    _ vehicle: WayJournalData, carName: String, now: Date = Date()
  ) -> WayJournalData {
    let timestamp = ISODate.string(from: now)
    var tripIDMap: [String: String] = [:]
    for trip in vehicle.trips {
      tripIDMap[trip.id] = UUID().uuidString.lowercased()
    }
    var settings = vehicle.settings
    settings.id = UUID().uuidString.lowercased()
    settings.carName = carName
    settings.createdAt = timestamp
    settings.updatedAt = timestamp

    let trips = vehicle.trips.map { trip -> TripRecord in
      var copy = trip
      copy.id = tripIDMap[trip.id] ?? UUID().uuidString.lowercased()
      return copy
    }
    let fuelRecords = vehicle.fuelRecords.map { record -> FuelRecord in
      var copy = record
      copy.id = UUID().uuidString.lowercased()
      copy.relatedTripID = record.relatedTripID.flatMap {
        tripIDMap[$0]
      }
      return copy
    }
    return WayJournalData(
      settings: settings, trips: trips, fuelRecords: fuelRecords)
  }

  static func cloneImportedVehicle(
    _ vehicle: WayJournalData, now: Date = Date()
  ) -> WayJournalData {
    cloneVehicle(
      vehicle, carName: "\(vehicle.settings.carName)（导入）", now: now)
  }

  static func addVehicle(
    store: WayJournalStore, carName: String, tankCapacity: Double,
    now: Date = Date()
  ) throws -> WayJournalStore {
    let name = carName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else {
      throw JournalError.message("请输入车辆名称。")
    }
    guard tankCapacity.isFinite, tankCapacity > 0 else {
      throw JournalError.message("油箱容量必须大于 0。")
    }
    var vehicle = WayJournalData.makeInitial(now: now)
    vehicle.settings.carName = name
    vehicle.settings.tankCapacity = tankCapacity
    vehicle.settings.updatedAt = ISODate.string(from: now)
    return WayJournalStore(
      activeVehicleID: vehicle.settings.id,
      vehicles: store.vehicles + [vehicle])
  }

  static func backupActiveVehicle(
    store: WayJournalStore, now: Date = Date()
  ) -> WayJournalStore {
    let current = store.activeVehicle
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    let backup = cloneVehicle(
      current,
      carName: "\(current.settings.carName) \(formatter.string(from: now))",
      now: now)
    var next = store
    next.vehicles.append(backup)
    return next
  }

  static func deleteVehicle(
    store: WayJournalStore, vehicleID: String
  ) throws -> WayJournalStore {
    guard store.vehicles.count > 1 else {
      throw JournalError.message("至少需要保留一辆车。")
    }
    let vehicles = store.vehicles.filter {
      $0.settings.id != vehicleID
    }
    guard let first = vehicles.first else {
      throw JournalError.message("至少需要保留一辆车。")
    }
    let activeID =
      vehicles.contains { $0.settings.id == store.activeVehicleID }
      ? store.activeVehicleID : first.settings.id
    return WayJournalStore(
      activeVehicleID: activeID, vehicles: vehicles)
  }

  static func renameActiveVehicle(
    data: WayJournalData, carName: String, now: Date = Date()
  ) -> WayJournalData {
    var next = data
    let trimmed = carName.trimmingCharacters(
      in: .whitespacesAndNewlines)
    next.settings.carName = trimmed.isEmpty ? "我的汽车" : trimmed
    next.settings.updatedAt = ISODate.string(from: now)
    return next
  }

  /// Import appends cloned vehicles and activates the first imported
  /// one, exactly like the web. Existing data is never replaced.
  static func importVehicles(
    store: WayJournalStore, parsed: WayJournalStore, now: Date = Date()
  ) -> WayJournalStore {
    let imported = parsed.vehicles.map {
      cloneImportedVehicle($0, now: now)
    }
    guard let first = imported.first else { return store }
    return WayJournalStore(
      activeVehicleID: first.settings.id,
      vehicles: store.vehicles + imported)
  }

  // MARK: Trip entry

  struct TripInput: Sendable {
    var date: Date
    var odometer: Double?
    /// Direct remaining-fuel input, already converted to liters.
    var fuelRemaining: Double?
    /// Consumption-mode input; when set, remaining fuel is derived.
    var tripConsumption: Double?
    var fuelPreference: FuelInputPreference
    var refueledDuringTrip: Bool
    var refuelAdded: Double?
    var refuelTotalCost: Double?
    var refuelStation: String = ""
    var historicalFuelTotalCost: Double?
    var initialTankAveragePrice: Double?
    var note: String = ""
  }

  /// Remaining fuel after applying the entry mode, or nil when the
  /// inputs are incomplete.
  static func resolvedFuelRemaining(
    data: WayJournalData, input: TripInput,
    excludingTripID: String? = nil
  ) -> Double? {
    if let consumption = input.tripConsumption {
      guard let odometer = input.odometer else { return nil }
      let base = baseData(data, excludingTripID: excludingTripID)
      return FuelCalculation.calculateFuelRemainingFromConsumption(
        date: input.date,
        fuelConsumption: consumption,
        fuelRecords: base.fuelRecords,
        odometer: odometer,
        refuelAdded: input.refueledDuringTrip
          ? (input.refuelAdded ?? 0) : 0,
        trips: base.trips)
    }
    return input.fuelRemaining
  }

  /// Live preview; nil when the form cannot produce a valid result yet.
  static func previewTrip(
    data: WayJournalData, input: TripInput,
    excludingTripID: String? = nil
  ) -> TripCalculationResult? {
    guard let odometer = input.odometer,
      let fuelRemaining = resolvedFuelRemaining(
        data: data, input: input, excludingTripID: excludingTripID)
    else { return nil }
    let base = baseData(data, excludingTripID: excludingTripID)
    return try? FuelCalculation.calculateTrip(
      date: input.date,
      odometer: odometer,
      fuelRemaining: fuelRemaining,
      trips: base.trips,
      fuelRecords: base.fuelRecords,
      settings: data.settings,
      refuelAdded: input.refueledDuringTrip
        ? (input.refuelAdded ?? 0) : 0,
      refuelTotalCost: input.refueledDuringTrip
        ? (input.refuelTotalCost ?? 0) : 0,
      initialTankAveragePrice: input.initialTankAveragePrice)
  }

  /// Validation in the same order as the web form. Returns the first
  /// problem, or nil when the input can be saved.
  static func validateTripInput(
    data: WayJournalData, input: TripInput,
    excludingTripID: String? = nil
  ) -> String? {
    let base = baseData(data, excludingTripID: excludingTripID)
    let latest = FuelCalculation.latestTrip(base.trips)
    let isInitial: Bool
    if let excludingTripID,
      let editing = data.trips.first(where: {
        $0.id == excludingTripID
      })
    {
      isInitial = Statistics.isInitialSnapshotTrip(
        settings: data.settings, trip: editing)
    } else {
      isInitial = latest == nil
    }

    guard let odometer = input.odometer else {
      return FuelCalculationError.invalidOdometer.message
    }
    if let latest, odometer < latest.odometer {
      return FuelCalculationError.odometerLessThanPrevious.message
    }
    if let excludingTripID {
      let neighbours = tripNeighbours(
        data: data, tripID: excludingTripID)
      if let next = neighbours.next, odometer > next.odometer {
        return
          "当前总里程不能大于下一条行程记录的总里程（\(Format.kilometers(next.odometer))）。"
      }
      if let bounds = tripDateEditBounds(
        data: data, tripID: excludingTripID)
      {
        if let lower = bounds.lower, input.date < lower {
          return
            "记录时间不能早于上一条记录（\(Format.dateTime(isoString: ISODate.string(from: lower)))）。"
        }
        if let upper = bounds.upper, input.date > upper {
          return
            "记录时间不能晚于下一条记录（\(Format.dateTime(isoString: ISODate.string(from: upper)))）。"
        }
      }
    }
    if let latest, let latestDate = ISODate.parse(latest.date),
      input.date < latestDate
    {
      return FuelCalculationError.tripDateBeforePrevious.message
    }
    if let consumption = input.tripConsumption,
      consumption < 0 || !consumption.isFinite
    {
      return "请填写有效的此次百公里油耗。"
    }
    if input.tripConsumption == nil, input.fuelRemaining == nil {
      return FuelCalculationError.invalidFuelRemaining.message
    }
    guard
      let fuelRemaining = resolvedFuelRemaining(
        data: data, input: input, excludingTripID: excludingTripID)
    else {
      return FuelCalculationError.invalidFuelRemaining.message
    }
    if fuelRemaining < 0
      || fuelRemaining > data.settings.tankCapacity
    {
      return FuelCalculationError.fuelRemainingOutOfRange.message
    }
    if input.refueledDuringTrip {
      guard let added = input.refuelAdded, added > 0 else {
        return FuelCalculationError.invalidFuelAdded.message
      }
      guard let cost = input.refuelTotalCost, cost > 0 else {
        return FuelCalculationError.invalidFuelTotalCost.message
      }
    }
    if isInitial {
      guard let historical = input.historicalFuelTotalCost,
        historical >= 0
      else {
        return "以前加油总花费预计不能小于 0。"
      }
      if fuelRemaining > 0 {
        guard let price = input.initialTankAveragePrice, price > 0
        else {
          return FuelCalculationError.invalidFuelPrice.message
        }
      }
    }
    do {
      _ = try FuelCalculation.calculateTrip(
        date: input.date,
        odometer: odometer,
        fuelRemaining: fuelRemaining,
        trips: base.trips,
        fuelRecords: base.fuelRecords,
        settings: data.settings,
        refuelAdded: input.refueledDuringTrip
          ? (input.refuelAdded ?? 0) : 0,
        refuelTotalCost: input.refueledDuringTrip
          ? (input.refuelTotalCost ?? 0) : 0,
        initialTankAveragePrice: input.initialTankAveragePrice)
    } catch let error as FuelCalculationError {
      return error.message
    } catch {
      return "请检查输入。"
    }
    return nil
  }

  /// Save a new trip (or the initial-state record). Generates the
  /// linked fuel record and initial snapshot exactly like the web.
  static func saveTrip(
    data: WayJournalData, input: TripInput, now: Date = Date()
  ) throws -> WayJournalData {
    if let problem = validateTripInput(data: data, input: input) {
      throw JournalError.message(problem)
    }
    return try buildTripData(
      data: data, input: input, editingTrip: nil, now: now)
  }

  /// Edit any trip in place (same ID/createdAt), then recalculate
  /// only it and the records after it. If any later record can no
  /// longer stand, the whole edit is refused and nothing changes.
  static func editTrip(
    data: WayJournalData, tripID: String, input: TripInput,
    now: Date = Date()
  ) throws -> WayJournalData {
    guard let trip = data.trips.first(where: { $0.id == tripID })
    else {
      throw JournalError.message("找不到这条记录。")
    }
    if let problem = validateTripInput(
      data: data, input: input, excludingTripID: tripID)
    {
      throw JournalError.message(problem)
    }
    let built = try buildTripData(
      data: data, input: input, editingTrip: trip, now: now)
    return try Recalculation.recalculate(
      data: built, fromTripID: tripID)
  }

  /// Kept for callers that edit the latest trip; same behaviour.
  static func editLatestTrip(
    data: WayJournalData, tripID: String, input: TripInput,
    now: Date = Date()
  ) throws -> WayJournalData {
    try editTrip(data: data, tripID: tripID, input: input, now: now)
  }

  /// Data as the edited trip sees it: only the trips before it on
  /// the timeline, so preview/validation for a middle record are
  /// computed against its real predecessor, not the latest record.
  private static func baseData(
    _ data: WayJournalData, excludingTripID: String?
  ) -> WayJournalData {
    guard let excludingTripID else { return data }
    var base = data
    let ordered = Recalculation.timelineTrips(data)
    if let index = ordered.firstIndex(where: {
      $0.id == excludingTripID
    }) {
      base.trips = Array(ordered[..<index])
    } else {
      base.trips.removeAll { $0.id == excludingTripID }
    }
    base.fuelRecords.removeAll { $0.relatedTripID == excludingTripID }
    return base
  }

  /// Neighbours of a trip on the timeline, for edit bounds.
  static func tripNeighbours(
    data: WayJournalData, tripID: String
  ) -> (previous: TripRecord?, next: TripRecord?) {
    let ordered = Recalculation.timelineTrips(data)
    guard let index = ordered.firstIndex(where: { $0.id == tripID })
    else { return (nil, nil) }
    return (
      index > 0 ? ordered[index - 1] : nil,
      index + 1 < ordered.count ? ordered[index + 1] : nil
    )
  }

  private static func buildTripData(
    data: WayJournalData, input: TripInput, editingTrip: TripRecord?,
    now: Date
  ) throws -> WayJournalData {
    let base = baseData(data, excludingTripID: editingTrip?.id)
    let isInitial =
      editingTrip.map {
        Statistics.isInitialSnapshotTrip(
          settings: data.settings, trip: $0)
      } ?? (FuelCalculation.latestTrip(base.trips) == nil)
    guard let odometer = input.odometer,
      let fuelRemaining = resolvedFuelRemaining(
        data: data, input: input,
        excludingTripID: editingTrip?.id)
    else {
      throw JournalError.message(
        FuelCalculationError.invalidFuelRemaining.message)
    }
    // The baseline never carries a mid-trip refuel.
    let refuelAdded =
      input.refueledDuringTrip && !isInitial
      ? (input.refuelAdded ?? 0) : 0
    let refuelTotalCost =
      input.refueledDuringTrip && !isInitial
      ? (input.refuelTotalCost ?? 0) : 0
    let initialPrice: Double? =
      isInitial
      ? (fuelRemaining > 0
        ? (input.initialTankAveragePrice ?? 0) : 0)
      : (base.trips.isEmpty
        ? editingTrip?.pricePerLiterUsed : nil)

    let result: TripCalculationResult
    do {
      result = try FuelCalculation.calculateTrip(
        date: input.date,
        odometer: odometer,
        fuelRemaining: fuelRemaining,
        trips: base.trips,
        fuelRecords: base.fuelRecords,
        settings: data.settings,
        refuelAdded: refuelAdded,
        refuelTotalCost: refuelTotalCost,
        initialTankAveragePrice: initialPrice)
    } catch let error as FuelCalculationError {
      throw JournalError.calculation(error)
    }

    let timestamp = ISODate.string(from: now)
    let tripID = editingTrip?.id ?? UUID().uuidString.lowercased()
    // A first record without a baseline has no predecessor to
    // calculate against; keep its stored derived figures.
    let preserveDerived =
      editingTrip != nil && base.trips.isEmpty && !isInitial
    let trip = TripRecord(
      id: tripID,
      date: ISODate.string(from: input.date),
      odometer: odometer,
      fuelRemaining: fuelRemaining,
      distance: preserveDerived
        ? (editingTrip?.distance ?? result.distance)
        : result.distance,
      fuelUsed: preserveDerived
        ? (editingTrip?.fuelUsed ?? result.fuelUsed)
        : result.fuelUsed,
      pricePerLiterUsed: preserveDerived
        ? (editingTrip?.pricePerLiterUsed
          ?? result.pricePerLiterUsed)
        : result.pricePerLiterUsed,
      cost: preserveDerived
        ? (editingTrip?.cost ?? result.cost) : result.cost,
      tankFuelCostAfterTrip: preserveDerived
        ? (editingTrip?.tankFuelCostAfterTrip
          ?? result.tankFuelCostAfterTrip)
        : result.tankFuelCostAfterTrip,
      fuelConsumption: preserveDerived
        ? (editingTrip?.fuelConsumption ?? result.fuelConsumption)
        : result.fuelConsumption,
      note: input.note,
      createdAt: editingTrip?.createdAt ?? timestamp
    )

    var fuelRecords = base.fuelRecords
    if input.refueledDuringTrip && !isInitial {
      let existing = data.fuelRecords.first {
        $0.relatedTripID == tripID
      }
      fuelRecords.append(
        FuelRecord(
          id: existing?.id ?? UUID().uuidString.lowercased(),
          date: ISODate.string(from: input.date),
          odometer: odometer,
          fuelAdded: refuelAdded,
          pricePerLiter: refuelTotalCost / refuelAdded,
          totalCost: refuelTotalCost,
          fuelRemainingAfter: fuelRemaining,
          station: input.refuelStation,
          note: "随行程记录生成",
          relatedTripID: tripID,
          createdAt: existing?.createdAt ?? timestamp
        ))
    }

    var settings = data.settings
    settings.fuelInputPreference = input.fuelPreference
    settings.updatedAt = timestamp
    if isInitial {
      settings.initialSnapshot = InitialVehicleSnapshot(
        odometer: odometer,
        fuelRemaining: fuelRemaining,
        fuelPercent: settings.tankCapacity == 0
          ? 0
          : (fuelRemaining / settings.tankCapacity) * 100,
        historicalFuelTotalCost: input.historicalFuelTotalCost ?? 0,
        historicalFuelPrice: initialPrice ?? 0,
        // Keep the snapshot timestamp in agreement with the
        // baseline record's own date, as date editing does.
        createdAt: ISODate.string(from: input.date)
      )
    }

    // Preserve original ordering (and every later record) when
    // editing; append when new. Later records are recalculated by
    // the caller, never dropped.
    var trips = data.trips
    if let editingTrip,
      let index = trips.firstIndex(where: {
        $0.id == editingTrip.id
      })
    {
      trips[index] = trip
    } else {
      trips.append(trip)
    }

    return WayJournalData(
      settings: settings, trips: trips, fuelRecords: fuelRecords)
  }

  // MARK: Deletion (any record, later records recalculated)

  static let baselineDeleteMessage =
    "初始基线在还有其他记录时不能删除，请先删除其他记录，或直接编辑基线数值。"
  static let linkedFuelMessage =
    "随行程生成的加油记录不能单独编辑或删除，请编辑对应行程。"

  static func deleteTrip(
    data: WayJournalData, tripID: String, now: Date = Date()
  ) throws -> WayJournalData {
    guard let trip = data.trips.first(where: { $0.id == tripID })
    else {
      throw JournalError.message("找不到这条记录。")
    }
    let isBaseline = Statistics.isInitialSnapshotTrip(
      settings: data.settings, trip: trip)
    if isBaseline && data.trips.count > 1 {
      // Kept identical to the historical refusal so existing
      // behaviour/tests around the baseline stay stable; the UI
      // explains it with baselineDeleteMessage.
      throw JournalError.message(deleteLatestOnlyMessage)
    }
    let nextTripID = tripNeighbours(data: data, tripID: tripID)
      .next?.id
    var next = data
    if isBaseline {
      next.settings.initialSnapshot = nil
    }
    next.trips.removeAll { $0.id == tripID }
    next.fuelRecords.removeAll { $0.relatedTripID == tripID }
    next.settings.updatedAt = ISODate.string(from: now)
    guard let nextTripID else { return next }
    return try Recalculation.recalculate(
      data: next, fromTripID: nextTripID)
  }

  static func deleteFuelRecord(
    data: WayJournalData, recordID: String, now: Date = Date()
  ) throws -> WayJournalData {
    guard
      let record = data.fuelRecords.first(where: { $0.id == recordID })
    else {
      throw JournalError.message("找不到这条记录。")
    }
    guard record.relatedTripID == nil else {
      throw JournalError.message(linkedFuelMessage)
    }
    var next = data
    next.fuelRecords.removeAll { $0.id == recordID }
    next.settings.updatedAt = ISODate.string(from: now)
    guard let recordDate = ISODate.parse(record.date),
      let fromTripID = Recalculation.firstTripID(
        onOrAfter: recordDate, in: next)
    else { return next }
    return try Recalculation.recalculate(
      data: next, fromTripID: fromTripID)
  }

  // MARK: Standalone fuel records
  //
  // The web only creates fuel records through a trip. Standalone entry
  // is a native superset built on the web's own `validateFuelRecord`;
  // such records join the between-trips calculation by date, which is
  // what that calculation was designed for.

  struct FuelInput: Sendable {
    var date: Date
    var odometer: Double?
    var fuelAdded: Double?
    var totalCost: Double?
    var fuelRemainingAfter: Double?
    var station: String = ""
    var note: String = ""
  }

  static func validateFuelInput(
    data: WayJournalData, input: FuelInput,
    editingRecordID: String? = nil
  ) -> String? {
    guard let odometer = input.odometer else {
      return FuelCalculationError.invalidOdometer.message
    }
    guard let fuelAdded = input.fuelAdded, fuelAdded > 0 else {
      return FuelCalculationError.invalidFuelAdded.message
    }
    guard let totalCost = input.totalCost, totalCost > 0 else {
      return FuelCalculationError.invalidFuelTotalCost.message
    }
    guard let remainingAfter = input.fuelRemainingAfter else {
      return FuelCalculationError.invalidFuelRemainingAfter.message
    }
    if let editingRecordID,
      let bounds = fuelDateEditBounds(
        data: data, recordID: editingRecordID)
    {
      if let lower = bounds.lower, input.date < lower {
        return
          "记录时间不能早于上一条记录（\(Format.dateTime(isoString: ISODate.string(from: lower)))）。"
      }
      if let upper = bounds.upper, input.date > upper {
        return
          "记录时间不能晚于下一条记录（\(Format.dateTime(isoString: ISODate.string(from: upper)))）。"
      }
    }
    // Odometer must sit between the trips around this record's
    // date, so a middle record can be edited without pretending it
    // is the latest one.
    let ordered = Recalculation.timelineTrips(data)
    let previousTrip = ordered.last {
      (ISODate.parse($0.date) ?? .distantPast) <= input.date
    }
    let nextTrip = ordered.first {
      (ISODate.parse($0.date) ?? .distantPast) > input.date
    }
    do {
      try FuelCalculation.validateFuelRecord(
        odometer: odometer,
        fuelAdded: fuelAdded,
        pricePerLiter: totalCost / fuelAdded,
        fuelRemainingAfter: remainingAfter,
        latestTripRecord: previousTrip,
        settings: data.settings)
    } catch let error as FuelCalculationError {
      return error.message
    } catch {
      return "请检查输入。"
    }
    if let nextTrip, odometer > nextTrip.odometer {
      return
        "加油时总里程不能大于下一条行程记录的总里程（\(Format.kilometers(nextTrip.odometer))）。"
    }
    return nil
  }

  static func saveFuelRecord(
    data: WayJournalData, input: FuelInput, editingRecordID: String? = nil,
    now: Date = Date()
  ) throws -> WayJournalData {
    if let problem = validateFuelInput(
      data: data, input: input, editingRecordID: editingRecordID)
    {
      throw JournalError.message(problem)
    }
    guard let odometer = input.odometer,
      let fuelAdded = input.fuelAdded,
      let totalCost = input.totalCost,
      let remainingAfter = input.fuelRemainingAfter
    else {
      throw JournalError.message("请检查输入。")
    }
    var next = data
    var affectedFrom = input.date
    if let editingRecordID {
      guard
        let index = next.fuelRecords.firstIndex(where: {
          $0.id == editingRecordID
        })
      else {
        throw JournalError.message("找不到这条记录。")
      }
      guard next.fuelRecords[index].relatedTripID == nil else {
        throw JournalError.message(linkedFuelMessage)
      }
      if let oldDate = ISODate.parse(next.fuelRecords[index].date) {
        affectedFrom = min(oldDate, input.date)
      }
      var record = next.fuelRecords[index]
      record.date = ISODate.string(from: input.date)
      record.odometer = odometer
      record.fuelAdded = fuelAdded
      record.pricePerLiter = totalCost / fuelAdded
      record.totalCost = totalCost
      record.fuelRemainingAfter = remainingAfter
      record.station = input.station
      record.note = input.note
      next.fuelRecords[index] = record
    } else {
      next.fuelRecords.append(
        FuelRecord(
          id: UUID().uuidString.lowercased(),
          date: ISODate.string(from: input.date),
          odometer: odometer,
          fuelAdded: fuelAdded,
          pricePerLiter: totalCost / fuelAdded,
          totalCost: totalCost,
          fuelRemainingAfter: remainingAfter,
          station: input.station,
          note: input.note,
          relatedTripID: nil,
          createdAt: ISODate.string(from: now)
        ))
    }
    next.settings.updatedAt = ISODate.string(from: now)
    guard
      let fromTripID = Recalculation.firstTripID(
        onOrAfter: affectedFrom, in: next)
    else { return next }
    return try Recalculation.recalculate(
      data: next, fromTripID: fromTripID)
  }

  // MARK: Date editing
  //
  // A record's time may move only between its neighbours on the
  // unified trip+fuel timeline, so ordering (and therefore every
  // distance/cost calculation) is preserved; only period attribution
  // changes. The initial baseline is the exception: it may move
  // arbitrarily far into the past, bounded above by the first real
  // record, because its stored time is when it was typed in, not
  // when the baseline actually applied.

  struct DateEditBounds: Equatable, Sendable {
    var lower: Date?
    var upper: Date?
  }

  private struct TimelineEvent {
    var id: String
    var date: Date
    var createdAt: Double
  }

  private static func timelineEvents(
    data: WayJournalData, excludingIDs: Set<String>
  ) -> [TimelineEvent] {
    var events: [TimelineEvent] = []
    for trip in data.trips where !excludingIDs.contains(trip.id) {
      if let date = ISODate.parse(trip.date) {
        events.append(
          TimelineEvent(
            id: trip.id, date: date,
            createdAt: ISODate.timeInterval(trip.createdAt)))
      }
    }
    for record in data.fuelRecords
    where !excludingIDs.contains(record.id) {
      if let date = ISODate.parse(record.date) {
        events.append(
          TimelineEvent(
            id: record.id, date: date,
            createdAt: ISODate.timeInterval(record.createdAt)))
      }
    }
    return events.sorted {
      if $0.date != $1.date { return $0.date < $1.date }
      return $0.createdAt < $1.createdAt
    }
  }

  private static func bounds(
    data: WayJournalData, excludingIDs: Set<String>,
    targetDate: Date, targetCreatedAt: Double
  ) -> DateEditBounds {
    let events = timelineEvents(data: data, excludingIDs: excludingIDs)
    var lower: Date?
    var upper: Date?
    for event in events {
      let isBefore =
        event.date < targetDate
        || (event.date == targetDate
          && event.createdAt < targetCreatedAt)
      if isBefore {
        lower = event.date
      } else if upper == nil {
        upper = event.date
      }
    }
    return DateEditBounds(lower: lower, upper: upper)
  }

  static func tripDateEditBounds(
    data: WayJournalData, tripID: String
  ) -> DateEditBounds? {
    guard let trip = data.trips.first(where: { $0.id == tripID }),
      let date = ISODate.parse(trip.date)
    else { return nil }
    let linkedIDs = Set(
      data.fuelRecords.filter { $0.relatedTripID == tripID }
        .map(\.id))
    if Statistics.isInitialSnapshotTrip(
      settings: data.settings, trip: trip)
    {
      let events = timelineEvents(
        data: data, excludingIDs: linkedIDs.union([tripID]))
      return DateEditBounds(lower: nil, upper: events.first?.date)
    }
    return bounds(
      data: data, excludingIDs: linkedIDs.union([tripID]),
      targetDate: date,
      targetCreatedAt: ISODate.timeInterval(trip.createdAt))
  }

  static func fuelDateEditBounds(
    data: WayJournalData, recordID: String
  ) -> DateEditBounds? {
    guard
      let record = data.fuelRecords.first(where: { $0.id == recordID })
    else { return nil }
    if let relatedTripID = record.relatedTripID {
      return tripDateEditBounds(data: data, tripID: relatedTripID)
    }
    guard let date = ISODate.parse(record.date) else { return nil }
    return bounds(
      data: data, excludingIDs: [recordID], targetDate: date,
      targetCreatedAt: ISODate.timeInterval(record.createdAt))
  }

  private static func validate(
    _ newDate: Date, within bounds: DateEditBounds
  ) throws {
    if let lower = bounds.lower, newDate < lower {
      throw JournalError.message(
        "时间不能早于上一条记录（\(Format.dateTime(isoString: ISODate.string(from: lower)))）。")
    }
    if let upper = bounds.upper, newDate > upper {
      throw JournalError.message(
        "时间不能晚于下一条记录（\(Format.dateTime(isoString: ISODate.string(from: upper)))）。")
    }
  }

  /// Move a trip (and its linked fuel record, which shares its time)
  /// to a new date. For the initial baseline this also moves the
  /// snapshot's own timestamp so both stay in agreement.
  static func updateTripDate(
    data: WayJournalData, tripID: String, newDate: Date,
    now: Date = Date()
  ) throws -> WayJournalData {
    guard let index = data.trips.firstIndex(where: { $0.id == tripID }),
      let bounds = tripDateEditBounds(data: data, tripID: tripID)
    else {
      throw JournalError.message("找不到这条记录。")
    }
    try validate(newDate, within: bounds)
    var next = data
    let dateString = ISODate.string(from: newDate)
    next.trips[index].date = dateString
    for fuelIndex in next.fuelRecords.indices
    where next.fuelRecords[fuelIndex].relatedTripID == tripID {
      next.fuelRecords[fuelIndex].date = dateString
    }
    if Statistics.isInitialSnapshotTrip(
      settings: data.settings, trip: data.trips[index])
    {
      next.settings.initialSnapshot?.createdAt = dateString
    }
    next.settings.updatedAt = ISODate.string(from: now)
    return next
  }

  static func updateFuelRecordDate(
    data: WayJournalData, recordID: String, newDate: Date,
    now: Date = Date()
  ) throws -> WayJournalData {
    guard
      let index = data.fuelRecords.firstIndex(where: {
        $0.id == recordID
      })
    else {
      throw JournalError.message("找不到这条记录。")
    }
    if let relatedTripID = data.fuelRecords[index].relatedTripID {
      return try updateTripDate(
        data: data, tripID: relatedTripID, newDate: newDate, now: now)
    }
    guard
      let bounds = fuelDateEditBounds(data: data, recordID: recordID)
    else {
      throw JournalError.message("找不到这条记录。")
    }
    try validate(newDate, within: bounds)
    var next = data
    next.fuelRecords[index].date = ISODate.string(from: newDate)
    next.settings.updatedAt = ISODate.string(from: now)
    return next
  }
}
