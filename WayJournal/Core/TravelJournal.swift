import Foundation

enum RoadScene: String, CaseIterable, Sendable {
  case coast = "Coast"
  case dawn = "Sunrise"
  case moon = "Moon"
  case pass = "Pass"

  case sakura = "Sakura"
  case bamboo = "Bamboo"
  case lavender = "Lavender"
  case dunes = "Dunes"
  case snow = "Snow"
  case aurora = "Aurora"

  var isNight: Bool { self == .moon || self == .aurora }

  var title: String {
    switch self {
    case .coast: "海岸公路"
    case .dawn: "湖畔晨雾"
    case .moon: "月下海湾"
    case .pass: "金秋山道"
    case .sakura: "樱花小径"
    case .bamboo: "雨后茶山"
    case .lavender: "薰衣草之丘"
    case .dunes: "大漠落日"
    case .snow: "雪岭晴空"
    case .aurora: "极光峡湾"
    }
  }

  // A monthly print also gives regular commuters a second scene without
  // depending on list position, filters or the day the ticket is opened.
  static func monthlyPrint(_ month: Int) -> Self {
    switch month {
    case 1, 2: return .snow
    case 3, 4: return .sakura
    case 5, 6: return .bamboo
    case 7: return .lavender
    case 8: return .coast
    case 9: return .dunes
    case 10, 11: return .pass
    default: return .aurora
    }
  }

  static func entry(for iso: String?, calendar: Calendar = .current) -> Self {
    guard let iso, let date = ISODate.parse(iso) else { return .coast }
    return entry(at: date, calendar: calendar)
  }

  static func entry(at date: Date, calendar: Calendar = .current) -> Self {
    let scene = cover(at: date, calendar: calendar)
    let day = calendar.component(.day, from: date)
    let month = calendar.component(.month, from: date)
    switch scene {
    case .moon where !day.isMultiple(of: 2):
      return month == 12 || month <= 2 ? .aurora : .dunes
    case .dawn, .coast:
      return day.isMultiple(of: 2) ? monthlyPrint(month) : scene
    default: return scene
    }
  }

  static func cover(at date: Date, calendar: Calendar = .current) -> Self {
    let hour = calendar.component(.hour, from: date)
    let month = calendar.component(.month, from: date)
    let winter = month == 12 || month <= 2
    if winter && (hour >= 22 || hour < 4) { return .aurora }
    if hour < 5 || hour >= 19 { return .moon }
    if hour < 9 { return .dawn }
    if hour >= 17 { return .dunes }
    if hour >= 16 { return .coast }
    switch month {
    case 3...5: return hour < 12 ? .sakura : .bamboo
    case 6...8: return hour < 12 ? .lavender : .coast
    case 9...11: return .pass
    default: return .snow
    }
  }
}

struct TravelReceipt: Identifiable, Sendable {
  enum Edition: Sendable { case trip, month, year }
  enum Stamp: Sendable { case scenic, best, milestone, monthly, annual }

  let id: String
  var vehicleName: String = ""
  let edition: Edition
  let serial: String
  let scene: RoadScene
  let stamp: Stamp
  let stats: TripStats
  let last: TripRecord
  let highlights: [(String, String)]

  var title: String {
    switch edition {
    case .trip: "行程小票"
    case .month: "月度长票"
    case .year: "年度行车纪念册"
    }
  }

  var caption: String {
    switch stamp {
    case .milestone: "千公里纪念"
    case .best: "油耗新低"
    case .monthly: "月度留念"
    case .annual: "年度留念"
    case .scenic: scene.title
    }
  }
}

/// All tickets are projections of one vehicle's current ledger. There is no
/// separate image store to reconcile after edits, deletes, imports or sync.
struct TicketBook {
  var trips = [TravelReceipt]()
  var months = [TravelReceipt]()
  var years = [TravelReceipt]()

  init(data: WayJournalData, calendar: Calendar = .current, includePeriods: Bool = true) {
    let driving = Statistics.visibleTrips(data).reversed().filter { $0.distance > 0 }
    var distance = 0.0
    var best: Double?
    var byMonth = [String: [TripRecord]]()
    var byYear = [String: [TripRecord]]()
    for (index, trip) in driving.enumerated() {
      let date = ISODate.parse(trip.date)
      let scene = date.map { RoadScene.entry(at: $0, calendar: calendar) } ?? .coast
      let prior = distance
      distance += trip.distance
      let milestone = floor(distance / 1000) > floor(prior / 1000)
      let eligible = trip.distance >= 10 && trip.fuelConsumption > 0
      let isBest = eligible && best.map { trip.fuelConsumption < $0 } == true
      if eligible { best = min(best ?? .infinity, trip.fuelConsumption) }
      var highlights: [(String, String)] = []
      if milestone {
        highlights.append(("累计记录突破", Format.kilometers(floor(distance / 1000) * 1000)))
      }
      if isBest { highlights.append(("单程油耗新低", "单程 ≥ 10 km")) }
      trips.append(TravelReceipt(
        id: trip.id, edition: .trip, serial: String(format: "%04d", index + 1),
        scene: scene, stamp: milestone ? .milestone : isBest ? .best : .scenic,
        stats: Statistics.tripStats([trip]), last: trip, highlights: highlights))
      if includePeriods, let date {
        let year = String(format: "%04d", calendar.component(.year, from: date))
        let month = String(format: "%02d", calendar.component(.month, from: date))
        byYear[year, default: []].append(trip)
        byMonth[year + "." + month, default: []].append(trip)
      }
    }
    trips.reverse()
    for i in trips.indices { trips[i].vehicleName = data.settings.carName }
    guard includePeriods else { return }
    for key in byMonth.keys.sorted(by: >) {
      guard let records = byMonth[key], let last = records.last,
            let date = ISODate.parse(last.date) else { continue }
      let longest = records.map(\.distance).max() ?? 0
      months.append(TravelReceipt(
        id: "month-" + key, vehicleName: data.settings.carName, edition: .month, serial: key,
        scene: .monthlyPrint(calendar.component(.month, from: date)),
        stamp: .monthly, stats: Statistics.tripStats(records), last: last,
        highlights: [("最长一程", Format.kilometers(longest))]))
    }
    for key in byYear.keys.sorted(by: >) {
      guard let records = byYear[key], let last = records.last,
            let longest = records.max(by: { $0.distance < $1.distance }) else { continue }
      let entries = months.reversed().filter { $0.serial.hasPrefix(key + ".") }.map {
        (String($0.serial.suffix(2)) + " 月",
         Format.kilometers($0.stats.distance) + " · " + Format.money($0.stats.cost))
      }
      years.append(TravelReceipt(
        id: "year-" + key, vehicleName: data.settings.carName, edition: .year, serial: key,
        scene: .entry(for: longest.date, calendar: calendar),
        stamp: .annual, stats: Statistics.tripStats(records), last: last,
        highlights: entries))
    }
  }
}
