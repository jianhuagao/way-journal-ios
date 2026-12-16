import Foundation

// Port of the web `lib/formatters.ts` plus the small text helpers that
// lived in the web component. Fixed decimal places match the web exactly.

enum Format {
  static func kilometers(_ value: Double) -> String {
    "\(fixed(value, 1)) km"
  }

  static func fuel(_ value: Double) -> String {
    "\(fixed(value, 2)) L"
  }

  static func money(_ value: Double) -> String {
    "¥\(fixed(value, 2))"
  }

  static func fuelPrice(_ value: Double) -> String {
    "¥\(fixed(value, 2))/L"
  }

  static func fuelConsumption(_ value: Double) -> String {
    "\(fixed(value, 2)) L/100km"
  }

  static func costPerKm(_ value: Double) -> String {
    value > 0 ? "¥\(fixed(value, 2))/km" : "--"
  }

  static func percent(_ value: Double) -> String {
    "\(fixed(value, 2))%"
  }

  /// `YYYY-MM-DD HH:mm` in the local time zone, like dayjs.
  static func dateTime(_ date: Date) -> String {
    formatter("yyyy-MM-dd HH:mm").string(from: date)
  }

  static func dateTime(isoString: String) -> String {
    guard let date = ISODate.parse(isoString) else { return isoString }
    return dateTime(date)
  }

  static func dateOnly(isoString: String) -> String {
    guard let date = ISODate.parse(isoString) else { return isoString }
    return formatter("yyyy-MM-dd").string(from: date)
  }

  static func timeOnly(isoString: String) -> String {
    guard let date = ISODate.parse(isoString) else { return "" }
    return formatter("HH:mm").string(from: date)
  }

  /// `12月16日` in the local time zone.
  static func monthDay(isoString: String) -> String {
    guard let date = ISODate.parse(isoString) else { return isoString }
    return formatter("M月d日").string(from: date)
  }

  static func shortDate(isoString: String) -> String {
    guard let date = ISODate.parse(isoString) else { return isoString }
    return formatter("MM-dd").string(from: date)
  }

  static func exportFileName(now: Date = Date()) -> String {
    "way-journal-\(formatter("yyyy-MM-dd").string(from: now)).json"
  }

  static func vehicleExportFileName(
    carName: String, now: Date = Date()
  ) -> String {
    let safeName =
      carName
      .replacingOccurrences(of: "/", with: "-")
      .replacingOccurrences(of: ":", with: "-")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let name = safeName.isEmpty ? "way-journal" : safeName
    return "\(name)-\(formatter("yyyy-MM-dd").string(from: now)).json"
  }

  /// Parse a user-typed number the way the web does: trim, accept a
  /// comma as the decimal separator, reject empty/non-finite input.
  static func parseNumber(_ text: String) -> Double? {
    let normalized =
      text
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: ",", with: ".")
    guard !normalized.isEmpty, let value = Double(normalized),
      value.isFinite
    else {
      return nil
    }
    return value
  }

  /// Shortest editable representation rounded to two decimals, matching
  /// the web `editableNumber`.
  static func editableNumber(_ value: Double) -> String {
    let rounded = (value * 100).rounded() / 100
    if rounded == rounded.rounded(), abs(rounded) < 1e15 {
      return String(Int(rounded))
    }
    var text = fixed(rounded, 2)
    while text.hasSuffix("0") { text.removeLast() }
    if text.hasSuffix(".") { text.removeLast() }
    return text
  }

  static func relativeRecordTime(
    isoString: String?, now: Date = Date()
  ) -> String {
    guard let isoString, let date = ISODate.parse(isoString) else {
      return "暂无记录"
    }
    let minutes = max(Int(now.timeIntervalSince(date) / 60), 0)
    if minutes < 1 { return "刚刚" }
    if minutes < 60 { return "\(minutes) 分钟前" }
    let hours = minutes / 60
    if hours < 24 { return "\(hours) 小时前" }
    return "\(hours / 24) 天前"
  }

  static func deltaPercentText(_ value: Double) -> String {
    guard value.isFinite, value != 0 else { return "持平" }
    let sign = value > 0 ? "+" : ""
    return "\(sign)\(fixed(value * 100, 0))%"
  }

  static func distanceDeltaText(current: Double, previous: Double) -> String {
    if previous <= 0, current <= 0 { return "暂无对比" }
    if previous <= 0 { return "新增 \(kilometers(current))" }
    let delta = current - previous
    if abs(delta) < 0.05 { return "基本持平" }
    return "\(delta > 0 ? "多开" : "少开") \(kilometers(abs(delta)))"
  }

  static func percentComparisonText(
    current: Double, previous: Double
  ) -> String {
    if previous <= 0, current <= 0 { return "暂无对比" }
    if previous <= 0 { return "上月暂无数据" }
    return deltaPercentText(current / previous - 1)
  }

  static func consumptionComparisonText(
    current: Double, previous: Double
  ) -> String {
    guard previous > 0, current > 0 else { return "暂无对比" }
    let delta = current - previous
    if abs(delta) < 0.005 { return "持平" }
    let sign = delta > 0 ? "+" : ""
    return "\(sign)\(fixed(delta, 2)) L/100km"
  }

  // MARK: Private

  private static func fixed(_ value: Double, _ places: Int) -> String {
    guard value.isFinite else { return "--" }
    return String(format: "%.\(places)f", value)
  }

  // DateFormatter creation is expensive and these helpers run per row
  // inside view bodies, so cache one formatter per pattern.
  private static let formatterLock = NSLock()
  nonisolated(unsafe) private static var formatterCache: [String: DateFormatter] = [:]

  private static func formatter(_ pattern: String) -> DateFormatter {
    formatterLock.lock()
    defer { formatterLock.unlock() }
    if let cached = formatterCache[pattern] {
      return cached
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = pattern
    formatterCache[pattern] = formatter
    return formatter
  }
}
