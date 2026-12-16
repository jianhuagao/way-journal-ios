import Foundation

// Port of the web `lib/fuel-calculation.ts`. Formulas, validation order,
// and user-facing messages are kept identical.

enum FuelCalculationError: Error, Equatable, Sendable {
  case invalidOdometer
  case invalidFuelRemaining
  case odometerLessThanPrevious
  case fuelRemainingOutOfRange
  case negativeFuelWithoutRefuel
  case negativeFuelWithRefuel
  case invalidFuelAdded
  case invalidFuelTotalCost
  case invalidFuelPrice
  case invalidFuelRemainingAfter
  case fuelOdometerLessThanLatestTrip
  case invalidTripDate
  case tripDateBeforePrevious
  case zeroDistanceWithFuelUsed

  var message: String {
    switch self {
    case .invalidOdometer: "请填写有效的当前总里程。"
    case .invalidFuelRemaining: "请填写有效的当前剩余油量。"
    case .odometerLessThanPrevious: "当前总里程不能小于上一次行程记录的总里程。"
    case .fuelRemainingOutOfRange: "当前剩余油量不能小于 0，也不能大于油箱容量。"
    case .negativeFuelWithoutRefuel:
      "本次剩余油量高于上次记录，但没有记录中途加油。请打开“中途加过油”并填写加油信息。"
    case .negativeFuelWithRefuel:
      "本次剩余油量超过“上次剩余油量 + 中途加油量”，请检查加油升数或当前剩余油量。"
    case .invalidFuelAdded: "加油升数必须大于 0。"
    case .invalidFuelTotalCost: "加油总价必须大于 0。"
    case .invalidFuelPrice: "油价必须大于 0。"
    case .invalidFuelRemainingAfter: "加油后剩余油量不能小于 0，也不能大于油箱容量。"
    case .fuelOdometerLessThanLatestTrip: "加油时总里程不能小于最近一次行程记录的总里程。"
    case .invalidTripDate: "请选择有效的记录时间。"
    case .tripDateBeforePrevious: "记录时间不能早于上一次行程记录。"
    case .zeroDistanceWithFuelUsed:
      "当前总里程没有变化，但剩余油量发生了变化。请检查总里程和剩余油量。"
    }
  }
}

enum FuelCalculation {
  /// Ordering used to find the "latest" record: odometer first, then
  /// record date, then creation time.
  static func compareByVehicleProgress(
    odometer lhsOdometer: Double, date lhsDate: String,
    createdAt lhsCreatedAt: String,
    odometer rhsOdometer: Double, date rhsDate: String,
    createdAt rhsCreatedAt: String
  ) -> Int {
    if lhsOdometer != rhsOdometer {
      return lhsOdometer < rhsOdometer ? -1 : 1
    }
    let lhsTime = ISODate.timeInterval(lhsDate)
    let rhsTime = ISODate.timeInterval(rhsDate)
    if lhsTime != rhsTime {
      return lhsTime < rhsTime ? -1 : 1
    }
    let lhsCreated = ISODate.timeInterval(lhsCreatedAt)
    let rhsCreated = ISODate.timeInterval(rhsCreatedAt)
    if lhsCreated == rhsCreated { return 0 }
    return lhsCreated < rhsCreated ? -1 : 1
  }

  static func latestTrip(_ trips: [TripRecord]) -> TripRecord? {
    trips.reduce(nil as TripRecord?) { latest, trip in
      guard let latest else { return trip }
      let order = compareByVehicleProgress(
        odometer: latest.odometer, date: latest.date,
        createdAt: latest.createdAt,
        odometer: trip.odometer, date: trip.date,
        createdAt: trip.createdAt)
      return order < 0 ? trip : latest
    }
  }

  static func latestFuelRecord(_ fuelRecords: [FuelRecord]) -> FuelRecord? {
    fuelRecords.reduce(nil as FuelRecord?) { latest, record in
      guard let latest else { return record }
      let order = compareByVehicleProgress(
        odometer: latest.odometer, date: latest.date,
        createdAt: latest.createdAt,
        odometer: record.odometer, date: record.date,
        createdAt: record.createdAt)
      return order < 0 ? record : latest
    }
  }

  static func tankFuelCostAfterTrip(_ trip: TripRecord) -> Double {
    if trip.tankFuelCostAfterTrip > 0 || trip.fuelRemaining == 0 {
      return trip.tankFuelCostAfterTrip
    }
    return trip.fuelRemaining * trip.pricePerLiterUsed
  }

  static func currentTankAveragePrice(trips: [TripRecord]) -> Double {
    guard let trip = latestTrip(trips), trip.fuelRemaining > 0 else {
      return 0
    }
    return tankFuelCostAfterTrip(trip) / trip.fuelRemaining
  }

  private static func fuelRecordsBetweenTrips(
    date: Date, fuelRecords: [FuelRecord], previousTrip: TripRecord
  ) -> [FuelRecord] {
    let start = ISODate.parse(previousTrip.date) ?? .distantPast
    let end = max(date, start)
    return fuelRecords.filter { record in
      guard let recordDate = ISODate.parse(record.date) else {
        return false
      }
      return recordDate > start && recordDate <= end
    }
  }

  static func calculateFuelRemainingFromConsumption(
    date: Date,
    fuelConsumption: Double,
    fuelRecords: [FuelRecord],
    odometer: Double,
    refuelAdded: Double = 0,
    trips: [TripRecord]
  ) -> Double? {
    guard let previousTrip = latestTrip(trips),
      odometer.isFinite,
      fuelConsumption.isFinite,
      fuelConsumption >= 0
    else {
      return nil
    }
    let distance = odometer - previousTrip.odometer
    let fuelAdded =
      fuelRecordsBetweenTrips(
        date: date, fuelRecords: fuelRecords,
        previousTrip: previousTrip
      ).reduce(0) { $0 + $1.fuelAdded } + refuelAdded
    return previousTrip.fuelRemaining + fuelAdded
      - (distance * fuelConsumption) / 100
  }

  static func calculateTrip(
    date: Date,
    odometer: Double,
    fuelRemaining: Double,
    trips: [TripRecord],
    fuelRecords: [FuelRecord],
    settings: VehicleSettings?,
    refuelAdded: Double = 0,
    refuelTotalCost: Double = 0,
    initialTankAveragePrice: Double? = nil
  ) throws -> TripCalculationResult {
    let tankCapacity = settings?.tankCapacity ?? 50
    guard odometer.isFinite, odometer >= 0 else {
      throw FuelCalculationError.invalidOdometer
    }
    guard fuelRemaining.isFinite, fuelRemaining >= 0,
      fuelRemaining <= tankCapacity
    else {
      throw FuelCalculationError.fuelRemainingOutOfRange
    }

    guard let previousTrip = latestTrip(trips) else {
      let price = initialTankAveragePrice ?? 0
      if price <= 0 && fuelRemaining > 0 {
        throw FuelCalculationError.invalidFuelPrice
      }
      return TripCalculationResult(
        distance: 0,
        fuelUsed: 0,
        pricePerLiterUsed: price,
        cost: 0,
        tankFuelCostAfterTrip: fuelRemaining * price,
        fuelConsumption: 0,
        isInitialRecord: true,
        hasFuelBetweenTrips: false
      )
    }

    guard odometer >= previousTrip.odometer else {
      throw FuelCalculationError.odometerLessThanPrevious
    }

    let fuelsBetweenTrips = fuelRecordsBetweenTrips(
      date: date, fuelRecords: fuelRecords, previousTrip: previousTrip)
    let historicalFuelAdded = fuelsBetweenTrips.reduce(0) {
      $0 + $1.fuelAdded
    }
    let fuelAdded = historicalFuelAdded + refuelAdded
    let hasFuelBetweenTrips =
      !fuelsBetweenTrips.isEmpty || refuelAdded > 0
    let distance = odometer - previousTrip.odometer
    let fuelUsed = previousTrip.fuelRemaining + fuelAdded - fuelRemaining
    let historicalFuelCost = fuelsBetweenTrips.reduce(0) {
      $0 + $1.totalCost
    }
    let addedFuelCost = historicalFuelCost + refuelTotalCost
    let previousTankCost = tankFuelCostAfterTrip(previousTrip)
    let availableFuel = previousTrip.fuelRemaining + fuelAdded
    let availableFuelCost = previousTankCost + addedFuelCost
    let averagePrice =
      availableFuel == 0 ? 0 : availableFuelCost / availableFuel

    if fuelUsed < 0 {
      throw hasFuelBetweenTrips
        ? FuelCalculationError.negativeFuelWithRefuel
        : FuelCalculationError.negativeFuelWithoutRefuel
    }
    if distance == 0 && fuelUsed > 0 {
      throw FuelCalculationError.zeroDistanceWithFuelUsed
    }

    let cost = fuelUsed * averagePrice
    return TripCalculationResult(
      distance: distance,
      fuelUsed: fuelUsed,
      pricePerLiterUsed: averagePrice,
      cost: cost,
      tankFuelCostAfterTrip: max(availableFuelCost - cost, 0),
      fuelConsumption: distance == 0
        ? 0 : (fuelUsed / distance) * 100,
      isInitialRecord: false,
      hasFuelBetweenTrips: hasFuelBetweenTrips
    )
  }

  static func validateFuelRecord(
    odometer: Double,
    fuelAdded: Double,
    pricePerLiter: Double,
    fuelRemainingAfter: Double,
    latestTripRecord: TripRecord?,
    settings: VehicleSettings?
  ) throws {
    let tankCapacity = settings?.tankCapacity ?? 50
    guard odometer.isFinite, odometer >= 0 else {
      throw FuelCalculationError.invalidOdometer
    }
    guard fuelAdded.isFinite, fuelAdded > 0 else {
      throw FuelCalculationError.invalidFuelAdded
    }
    guard pricePerLiter.isFinite, pricePerLiter > 0 else {
      throw FuelCalculationError.invalidFuelPrice
    }
    guard fuelRemainingAfter.isFinite, fuelRemainingAfter >= 0,
      fuelRemainingAfter <= tankCapacity
    else {
      throw FuelCalculationError.invalidFuelRemainingAfter
    }
    if let latestTripRecord, odometer < latestTripRecord.odometer {
      throw FuelCalculationError.fuelOdometerLessThanLatestTrip
    }
  }
}
