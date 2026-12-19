import Foundation

// Port of the statistics helpers from the web component: dashboard
// figures, report ranges, rolling averages, best/worst trips, anomaly
// hints, the driving heatmap, and history grouping.

enum ReportRange: String, CaseIterable, Sendable {
  case month
  case previousMonth
  case year
  case all

  var label: String {
    switch self {
    case .month: "本月"
    case .previousMonth: "上月"
    case .year: "一年"
    case .all: "全部"
    }
  }
}

struct TripStats: Equatable, Sendable {
  var distance: Double
  var fuelUsed: Double
  var cost: Double
  var count: Int

  var averageConsumption: Double {
    distance == 0 ? 0 : (fuelUsed / distance) * 100
  }

  var costPerKm: Double {
    distance == 0 ? 0 : cost / distance
  }

  static let zero = TripStats(distance: 0, fuelUsed: 0, cost: 0, count: 0)
}

enum Statistics {
  static func sortByDateDescending<T>(
    _ items: [T], date: (T) -> String, createdAt: (T) -> String
  ) -> [T] {
    // Parse each date once up front. Parsing inside the comparator
    // re-parses the same strings O(n log n) times and was the main
    // cause of multi-second view-body evaluations.
    items
      .map {
        (
          item: $0,
          date: ISODate.timeInterval(date($0)),
          createdAt: ISODate.timeInterval(createdAt($0))
        )
      }
      .sorted { lhs, rhs in
        if lhs.date != rhs.date { return lhs.date > rhs.date }
        return lhs.createdAt > rhs.createdAt
      }
      .map(\.item)
  }

  static func sortByDateAscending<T>(
    _ items: [T], date: (T) -> String, createdAt: (T) -> String
  ) -> [T] {
    items
      .map {
        (
          item: $0,
          date: ISODate.timeInterval(date($0)),
          createdAt: ISODate.timeInterval(createdAt($0))
        )
      }
      .sorted { lhs, rhs in
        if lhs.date != rhs.date { return lhs.date < rhs.date }
        return lhs.createdAt < rhs.createdAt
      }
      .map(\.item)
  }

  static func sortedTripsDescending(_ trips: [TripRecord]) -> [TripRecord] {
    sortByDateDescending(trips, date: \.date, createdAt: \.createdAt)
  }

  static func sortedTripsAscending(_ trips: [TripRecord]) -> [TripRecord] {
    sortByDateAscending(trips, date: \.date, createdAt: \.createdAt)
  }

  static func sortedFuelAscending(
    _ records: [FuelRecord]
  ) -> [FuelRecord] {
    sortByDateAscending(records, date: \.date, createdAt: \.createdAt)
  }

  static func sortedFuelDescending(
    _ records: [FuelRecord]
  ) -> [FuelRecord] {
    sortByDateDescending(records, date: \.date, createdAt: \.createdAt)
  }

  static func isInitialSnapshotTrip(
    settings: VehicleSettings, trip: TripRecord
  ) -> Bool {
    guard let snapshot = settings.initialSnapshot else { return false }
    return trip.distance == 0
      && trip.fuelUsed == 0
      && trip.cost == 0
      && abs(trip.odometer - snapshot.odometer) < 0.001
      && abs(trip.fuelRemaining - snapshot.fuelRemaining) < 0.001
  }

  /// The synthetic initial-baseline record, if one exists. It is a
  /// real point on the timeline (shown in history, time-editable),
  /// but it is not a driving trip: charts, heatmaps, and period
  /// reports exclude it, while the all-time totals include its
  /// odometer and historical fuel cost.
  static func initialTrip(_ data: WayJournalData) -> TripRecord? {
    data.trips.first {
      isInitialSnapshotTrip(settings: data.settings, trip: $0)
    }
  }

  /// Trips shown in reports: the synthetic initial-state record is
  /// excluded from driving statistics.
  static func visibleTrips(_ data: WayJournalData) -> [TripRecord] {
    sortedTripsDescending(data.trips).filter {
      !isInitialSnapshotTrip(settings: data.settings, trip: $0)
    }
  }

  static func tripStats(_ records: [TripRecord]) -> TripStats {
    TripStats(
      distance: records.reduce(0) { $0 + $1.distance },
      fuelUsed: records.reduce(0) { $0 + $1.fuelUsed },
      cost: records.reduce(0) { $0 + $1.cost },
      count: records.count
    )
  }

  /// All-time totals including the initial baseline: distance adds
  /// the baseline odometer, cost adds the historical fuel spend, and
  /// fuel adds the historical litres implied by the historical price
  /// (when one was recorded). `count` stays the driving-trip count.
  static func lifetimeStats(_ data: WayJournalData) -> TripStats {
    var stats = tripStats(visibleTrips(data))
    if let snapshot = data.settings.initialSnapshot {
      stats.distance += snapshot.odometer
      stats.cost += snapshot.historicalFuelTotalCost
      if snapshot.historicalFuelPrice > 0 {
        stats.fuelUsed +=
          snapshot.historicalFuelTotalCost
          / snapshot.historicalFuelPrice
      }
    }
    return stats
  }

  static func monthToDateComparison(
    _ records: [TripRecord], now: Date, calendar: Calendar = .current
  ) -> [TripRecord] {
    let day = calendar.component(.day, from: now)
    return tripsInMonth(records, monthOffset: -1, now: now, calendar: calendar)
      .filter { trip in
        guard let date = ISODate.parse(trip.date) else { return false }
        return calendar.component(.day, from: date) <= day
      }
  }

  static func tripsInMonth(
    _ records: [TripRecord], monthOffset: Int, now: Date = Date(),
    calendar: Calendar = .current
  ) -> [TripRecord] {
    guard
      let target = calendar.date(
        byAdding: .month, value: monthOffset, to: now),
      let start = calendar.date(
        from: calendar.dateComponents([.year, .month], from: target)),
      let end = calendar.date(byAdding: .month, value: 1, to: start)
    else {
      return []
    }
    return records.filter { trip in
      guard let date = ISODate.parse(trip.date) else { return false }
      return date >= start && date < end && date <= now
    }
  }

  static func isInReportRange(
    isoString: String, range: ReportRange, now: Date = Date(),
    calendar: Calendar = .current
  ) -> Bool {
    if range == .all { return true }
    guard let date = ISODate.parse(isoString) else { return false }
    guard date <= now else { return false }
    switch range {
    case .all:
      return true
    case .month:
      return calendar.isDate(date, equalTo: now, toGranularity: .month)
    case .previousMonth:
      guard
        let previous = calendar.date(
          byAdding: .month, value: -1, to: now)
      else { return false }
      return calendar.isDate(
        date, equalTo: previous, toGranularity: .month)
    case .year:
      guard
        let startDay = calendar.date(
          byAdding: .day, value: -364, to: now)
      else { return false }
      return date >= calendar.startOfDay(for: startDay)
    }
  }

  static func filterTrips(
    _ records: [TripRecord], range: ReportRange, now: Date = Date()
  ) -> [TripRecord] {
    records.filter {
      isInReportRange(isoString: $0.date, range: range, now: now)
    }
  }

  static func filterFuelRecords(
    _ records: [FuelRecord], range: ReportRange, now: Date = Date()
  ) -> [FuelRecord] {
    records.filter {
      isInReportRange(isoString: $0.date, range: range, now: now)
    }
  }

  /// Rolling average consumption over the last `windowSize` driving
  /// trips up to and including `index` (records in ascending order).
  static func rollingAverage(
    _ records: [TripRecord], index: Int, windowSize: Int = 5
  ) -> Double {
    guard records.indices.contains(index) else { return 0 }
    let start = max(index - windowSize + 1, 0)
    let window = records[start...index].filter { $0.distance > 0 }
    return tripStats(Array(window)).averageConsumption
  }

  static func bestTrip(
    _ records: [TripRecord], byCostPerKm: Bool
  ) -> TripRecord? {
    records.filter { $0.distance > 0 }.min { lhs, rhs in
      value(of: lhs, byCostPerKm: byCostPerKm)
        < value(of: rhs, byCostPerKm: byCostPerKm)
    }
  }

  static func worstTrip(
    _ records: [TripRecord], byCostPerKm: Bool
  ) -> TripRecord? {
    // The web seeds the running worst at 0, so a record only wins
    // when its value is strictly positive.
    records.filter { $0.distance > 0 }.reduce(nil as TripRecord?) {
      worst, trip in
      let tripValue = value(of: trip, byCostPerKm: byCostPerKm)
      let worstValue =
        worst.map {
          value(of: $0, byCostPerKm: byCostPerKm)
        } ?? 0
      return tripValue > worstValue ? trip : worst
    }
  }

  private static func value(
    of trip: TripRecord, byCostPerKm: Bool
  ) -> Double {
    byCostPerKm ? trip.cost / trip.distance : trip.fuelConsumption
  }

  static func consumptionAnomalyText(
    trip: TripRecord, trips: [TripRecord]
  ) -> String? {
    consumptionAnomalyTexts(trips: trips)[trip.id]
  }

  /// Anomaly text for every trip, computed with a single sort.
  /// Calling the per-trip variant in a list row re-sorts all trips
  /// for every row.
  static func consumptionAnomalyTexts(
    trips: [TripRecord]
  ) -> [String: String] {
    let ordered = sortedTripsDescending(
      trips.filter { $0.distance > 0 })
    var texts: [String: String] = [:]
    for (index, trip) in ordered.enumerated() {
      let reference = tripStats(
        Array(ordered.dropFirst(index + 1).prefix(10)))
      guard reference.averageConsumption > 0,
        trip.fuelConsumption > reference.averageConsumption * 1.25
      else { continue }
      let delta = Format.deltaPercentText(
        trip.fuelConsumption / reference.averageConsumption - 1)
      texts[trip.id] = "油耗高于近 \(reference.count) 次 \(delta)"
    }
    return texts
  }

  static func fuelPriceAnomalyText(
    record: FuelRecord, records: [FuelRecord]
  ) -> String? {
    fuelPriceAnomalyTexts(records: records)[record.id]
  }

  static func fuelPriceAnomalyTexts(
    records: [FuelRecord]
  ) -> [String: String] {
    let ordered = sortedFuelDescending(records)
    var texts: [String: String] = [:]
    for (index, record) in ordered.enumerated() {
      let reference = Array(ordered.dropFirst(index + 1).prefix(10))
      guard !reference.isEmpty else { continue }
      let averagePrice =
        reference.reduce(0) { $0 + $1.pricePerLiter }
        / Double(reference.count)
      guard averagePrice > 0,
        record.pricePerLiter > averagePrice * 1.15
      else { continue }
      let delta = Format.deltaPercentText(
        record.pricePerLiter / averagePrice - 1)
      texts[record.id] = "油价高于近 \(reference.count) 次 \(delta)"
    }
    return texts
  }

  static func daysSince(isoString: String, now: Date = Date()) -> Int {
    guard let date = ISODate.parse(isoString) else { return 0 }
    return max(Int(now.timeIntervalSince(date) / 86_400), 0)
  }

  // MARK: History grouping （今天 / 本周 / 更早）

  struct HistoryGroup<Record: Identifiable>: Identifiable {
    var title: String
    var records: [Record]
    var id: String { title }
  }

  static func groupHistory<Record: Identifiable>(
    _ records: [Record], date: (Record) -> String, now: Date = Date(),
    calendar: Calendar = .current
  ) -> [HistoryGroup<Record>] {
    var groups: [HistoryGroup<Record>] = []
    let today = calendar.startOfDay(for: now)
    for record in records {
      let recordDay = ISODate.parse(date(record)).map {
        calendar.startOfDay(for: $0)
      }
      let diffDays =
        recordDay.map {
          calendar.dateComponents([.day], from: $0, to: today).day
            ?? Int.max
        } ?? Int.max
      let title = diffDays == 0 ? "今天" : diffDays < 7 ? "本周" : "更早"
      if let index = groups.firstIndex(where: { $0.title == title }) {
        groups[index].records.append(record)
      } else {
        groups.append(
          HistoryGroup(title: title, records: [record]))
      }
    }
    return groups
  }

  // MARK: Driving heatmap (last 371 days, web parity)

  struct HeatmapDay: Identifiable, Equatable, Sendable {
    var date: Date
    var distance: Double
    var id: Date { date }
  }

  static func heatmapDays(
    trips: [TripRecord], now: Date = Date(),
    calendar: Calendar = .current
  ) -> [HeatmapDay] {
    var dailyDistance: [Date: Double] = [:]
    for trip in trips {
      guard let date = ISODate.parse(trip.date) else { continue }
      let day = calendar.startOfDay(for: date)
      dailyDistance[day, default: 0] += trip.distance
    }
    let today = calendar.startOfDay(for: now)
    guard
      let start = calendar.date(byAdding: .day, value: -370, to: today)
    else { return [] }
    return (0..<371).compactMap { offset in
      guard
        let day = calendar.date(
          byAdding: .day, value: offset, to: start)
      else { return nil }
      return HeatmapDay(date: day, distance: dailyDistance[day] ?? 0)
    }
  }
}

// MARK: - Dashboard derived figures

struct DashboardFigures: Sendable {
  var currentFuelRemaining: Double
  var currentOdometer: Double
  var fuelProgress: Double
  var fuelPercent: Int
  var estimatedRange: Double
  var rangeConsumption: Double
  var rangeConsumptionBasis: String
  var rangeConfidence: String
  var tankAveragePrice: Double
  var estimatedRefillCost: Double
  var lowRangeAlert: Bool
  var monthStats: TripStats
  var previousMonthStats: TripStats
  var latestDrivingTrip: TripRecord?
  var hasConsumptionAlert: Bool
  var latestConsumptionDeltaRatio: Double

  static func compute(
    data: WayJournalData, now: Date = Date()
  ) -> DashboardFigures {
    let settings = data.settings
    let latestTrip = FuelCalculation.latestTrip(data.trips)
    let lastTripTime = latestTrip.flatMap { ISODate.parse($0.date) } ?? .distantPast
    let additions = Statistics.sortedFuelAscending(data.fuelRecords.filter {
      $0.relatedTripID == nil && (ISODate.parse($0.date) ?? .distantPast) > lastTripTime
    })
    let currentFuel = additions.last?.fuelRemainingAfter ?? latestTrip?.fuelRemaining ?? 0
    var tankPrice = FuelCalculation.currentTankAveragePrice(trips: data.trips)
    for fill in additions {
      let carry = max(0, fill.fuelRemainingAfter - fill.fuelAdded)
      if tankPrice > 0 && fill.fuelAdded > 0 {
        tankPrice = (carry * tankPrice + fill.totalCost) / (carry + fill.fuelAdded)
      } else {
        tankPrice = fill.pricePerLiter
      }
    }
    let progress =
      settings.tankCapacity > 0
      ? min(max(currentFuel / settings.tankCapacity, 0), 1) : 0

    let drivingTrips = Statistics.sortedTripsDescending(
      data.trips.filter { $0.distance > 0 })
    let currentMonthStats = Statistics.tripStats(
      Statistics.tripsInMonth(drivingTrips, monthOffset: 0, now: now))
    let previousMonthStats = Statistics.tripStats(
      Statistics.monthToDateComparison(drivingTrips, now: now))

    let latestDriving = drivingTrips.first
    let referenceStats = Statistics.tripStats(
      Array(
        drivingTrips.filter { $0.id != latestDriving?.id }
          .prefix(5)))
    let deltaRatio: Double = {
      guard let latestDriving,
        referenceStats.averageConsumption > 0
      else { return 0 }
      return
        (latestDriving.fuelConsumption
        - referenceStats.averageConsumption)
        / referenceStats.averageConsumption
    }()
    let hasAlert =
      referenceStats.count >= 3 && referenceStats.distance >= 50
      && referenceStats.averageConsumption > 0
      && (latestDriving?.fuelConsumption ?? 0)
        > referenceStats.averageConsumption * 1.25

    let sample = Statistics.tripStats(Array(drivingTrips.prefix(10)))
    let rangeConsumption = sample.averageConsumption
    let basis = rangeConsumption > 0
      ? "近 \(sample.count) 次综合油耗" : "等待有效油耗"
    let estimatedRange =
      rangeConsumption > 0
      ? (currentFuel / rangeConsumption) * 100 : 0
    let confidence =
      sample.count >= 3 && sample.distance >= 100 && rangeConsumption > 0
      ? Format.kilometers(sample.distance) + " 样本"
      : latestTrip != nil ? "样本较少" : "等待首条行程"

    let refillNeeded = max(settings.tankCapacity - currentFuel, 0)

    return DashboardFigures(
      currentFuelRemaining: currentFuel,
      currentOdometer: additions.last?.odometer ?? latestTrip?.odometer ?? 0,
      fuelProgress: progress,
      fuelPercent: Int((progress * 100).rounded()),
      estimatedRange: estimatedRange,
      rangeConsumption: rangeConsumption,
      rangeConsumptionBasis: basis,
      rangeConfidence: confidence,
      tankAveragePrice: tankPrice,
      estimatedRefillCost: refillNeeded * (FuelCalculation.latestFuelRecord(data.fuelRecords)?.pricePerLiter ?? tankPrice),
      lowRangeAlert: latestTrip != nil && (currentFuel == 0 || (rangeConsumption > 0 && estimatedRange < 80)),
      monthStats: currentMonthStats,
      previousMonthStats: previousMonthStats,
      latestDrivingTrip: latestDriving,
      hasConsumptionAlert: hasAlert,
      latestConsumptionDeltaRatio: deltaRatio
    )
  }
}

/// Compare adjacent, equally sized blocks ending at the selected range's last trip.
struct RunningCostChange {
  let earlier: TripStats
  let recent: TripStats

  init?(ascending trips: [TripRecord]) {
    let driving = trips.filter { $0.distance > 0 }
    let size = min(5, driving.count / 2)
    guard size >= 3 else { return nil }
    recent = Statistics.tripStats(Array(driving.suffix(size)))
    earlier = Statistics.tripStats(Array(driving.dropLast(size).suffix(size)))
    guard min(earlier.distance, recent.distance) >= 50,
      min(earlier.fuelUsed, recent.fuelUsed) > 0,
      min(earlier.cost, recent.cost) > 0 else { return nil }
  }

  var difference: Double { 100 * (recent.costPerKm - earlier.costPerKm) }

  // Midpoint decomposition shares the interaction term equally between factors.
  var consumptionEffect: Double {
    let meanPrice = (earlier.cost / earlier.fuelUsed + recent.cost / recent.fuelUsed) / 2
    return (recent.averageConsumption - earlier.averageConsumption) * meanPrice
  }

  var priceEffect: Double { difference - consumptionEffect }
}
