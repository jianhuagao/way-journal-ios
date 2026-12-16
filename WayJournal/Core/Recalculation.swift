import Foundation

// Recompute derived trip figures after an edit or deletion.
//
// Only records at or after the affected position on the timeline are
// recalculated; everything before keeps its stored values untouched,
// exactly as the user asked. The function is pure: it either returns
// a fully consistent new value or throws, so a failed recalculation
// can never partially commit or crash the app.

enum Recalculation {
  /// Trips in timeline order (record date, then creation time).
  static func timelineTrips(_ data: WayJournalData) -> [TripRecord] {
    Statistics.sortByDateAscending(
      data.trips, date: \.date, createdAt: \.createdAt)
  }

  /// First trip whose derived figures a fuel record dated `date` can
  /// influence: the first trip on or after that date, because a fuel
  /// record counts toward the trip whose interval contains it.
  static func firstTripID(
    onOrAfter date: Date, in data: WayJournalData
  ) -> String? {
    timelineTrips(data).first {
      (ISODate.parse($0.date) ?? .distantPast) >= date
    }?.id
  }

  /// Recalculate `fromTripID` and every trip after it. Trips before
  /// it are returned byte-for-byte identical.
  static func recalculate(
    data: WayJournalData, fromTripID: String
  ) throws -> WayJournalData {
    let ordered = timelineTrips(data)
    guard
      let startIndex = ordered.firstIndex(where: {
        $0.id == fromTripID
      })
    else {
      return data
    }

    var prefix = Array(ordered[..<startIndex])
    var recalculatedByID: [String: TripRecord] = [:]

    for trip in ordered[startIndex...] {
      var next = trip
      if Statistics.isInitialSnapshotTrip(
        settings: data.settings, trip: trip)
      {
        let price =
          data.settings.initialSnapshot?.historicalFuelPrice
          ?? trip.pricePerLiterUsed
        next.distance = 0
        next.fuelUsed = 0
        next.pricePerLiterUsed = price
        next.cost = 0
        next.tankFuelCostAfterTrip = trip.fuelRemaining * price
        next.fuelConsumption = 0
      } else if prefix.isEmpty {
        // No predecessor to calculate against (legacy data without a
        // baseline): keep the stored derived figures as they are.
      } else {
        guard let date = ISODate.parse(trip.date) else {
          throw JournalError.message(
            "重算失败：\(trip.date) 的记录时间无效，修改未保存。")
        }
        do {
          // The linked refuel record already sits in fuelRecords with
          // this trip's date, so calculateTrip picks it up as fuel
          // between trips; passing refuelAdded again would double it.
          let result = try FuelCalculation.calculateTrip(
            date: date,
            odometer: trip.odometer,
            fuelRemaining: trip.fuelRemaining,
            trips: prefix,
            fuelRecords: data.fuelRecords,
            settings: data.settings)
          next.distance = result.distance
          next.fuelUsed = result.fuelUsed
          next.pricePerLiterUsed = result.pricePerLiterUsed
          next.cost = result.cost
          next.tankFuelCostAfterTrip = result.tankFuelCostAfterTrip
          next.fuelConsumption = result.fuelConsumption
        } catch let error as FuelCalculationError {
          throw JournalError.message(
            "重算失败：\(Format.dateTime(isoString: trip.date)) 的记录无法成立（\(error.message)）请调整本次修改，修改未保存。"
          )
        }
      }
      recalculatedByID[next.id] = next
      prefix.append(next)
    }

    var result = data
    result.trips = data.trips.map { recalculatedByID[$0.id] ?? $0 }
    return result
  }
}
