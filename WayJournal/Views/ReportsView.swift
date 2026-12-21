import Charts
import SwiftUI

struct ReportsView: View {
  @Environment(JournalStore.self) private var journal
  @State private var range: ReportRange = .all
  @State private var focus: Focus = .efficiency
  @State private var appeared = false

  private enum Focus: String, CaseIterable {
    case efficiency
    case fuel

    var label: String {
      switch self {
      case .efficiency: "行驶与油耗"
      case .fuel: "购油与支出"
      }
    }
  }

  private var data: WayJournalData { journal.data }

  private var visibleTrips: [TripRecord] {
    Statistics.visibleTrips(data)
  }

  private var orderedTrips: [TripRecord] {
    Statistics.filterTrips(Array(visibleTrips.reversed()), range: range)
  }

  private var orderedFuelRecords: [FuelRecord] {
    Statistics.filterFuelRecords(
      Statistics.sortByDateAscending(
        data.fuelRecords, date: \.date, createdAt: \.createdAt),
      range: range)
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: Design.cardSpacing) {
          controlsCard
            .staggeredEntrance(index: 0, appeared: appeared)
          if focus == .efficiency {
            efficiencyContent
          } else {
            fuelContent
          }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
      }
      .journalBackground()
      .navigationTitle("行车分析")
      .navigationBarTitleDisplayMode(.inline)
      .onAppear { appeared = true }
    }
  }

  private var controlsCard: some View {
    VStack(spacing: 14) {
      VStack(alignment: .leading, spacing: 8) {
        Text("WAY JOURNAL    /    旅途账页").font(.caption.monospaced().bold())
        VehicleSignature(name: data.settings.carName, size: 33)
        Spacer(minLength: 16)
        HStack {
          Picker("统计范围", selection: $range) {
            ForEach(ReportRange.allCases, id: \.self) { Text($0.label).tag($0) }
          }
          .pickerStyle(.menu).buttonStyle(.glass)
          Spacer()
          Image(systemName: "book.pages").font(.title2)
        }
      }
      .padding(20)
      .foregroundStyle(Color.white)
      .frame(maxWidth: .infinity, minHeight: 158, alignment: .leading)
      .background {
        GeometryReader { geo in
          Image(focus == .efficiency ? "Coast" : "Pass").resizable().scaledToFill()
            .frame(width: geo.size.width, height: geo.size.height,
                   alignment: Alignment(horizontal: .center, vertical: .focalThreeQuarters))
            .clipped()
            .overlay(LinearGradient(colors: [.black.opacity(0.76), .black.opacity(0.08)],
                                    startPoint: .leading, endPoint: .trailing))
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 22))
      Picker("分析焦点", selection: $focus) {
        ForEach(Focus.allCases, id: \.self) { Text($0.label).tag($0) }
      }.pickerStyle(.segmented)
    }
  }

  @ViewBuilder
  private var efficiencyContent: some View {
    let trips = orderedTrips.filter { $0.distance > 0 }
    let stats = Statistics.tripStats(trips)
    if !trips.isEmpty {
      JournalPlot(trips: trips, cost: false)
      CostReview(trips: trips)
      JournalPlot(trips: trips, cost: true)
    } else {
      ContentUnavailableView("本期还没有行驶记录", systemImage: "road.lanes",
        description: Text("换个时间范围，或记录下一次行驶。"))
    }
    if stats.count > 0 || (range == .all && data.settings.initialSnapshot != nil) {
      VStack(alignment: .leading, spacing: 13) {
        SectionTitle(title: range.label + " · 里程账", systemImage: "book")
        StatRow(title: "记录里程", value: Format.kilometers(stats.distance))
        StatRow(title: "消耗燃油", value: Format.fuel(stats.fuelUsed))
        StatRow(title: "估算油费", value: Format.money(stats.cost))
        StatRow(title: "每公里成本", value: Format.costPerKm(stats.costPerKm))
        if range == .all, data.settings.initialSnapshot != nil {
          let total = Statistics.lifetimeStats(data)
          Divider()
          StatRow(title: "总里程（含建档前）", value: Format.kilometers(total.distance))
          StatRow(title: "总油费（含建档前）", value: Format.money(total.cost))
        }
      }.page()
    }
  }

  @ViewBuilder
  private var fuelContent: some View {
    let records = orderedFuelRecords
    let liters = records.reduce(0) { $0 + $1.fuelAdded }
    let spend = records.reduce(0) { $0 + $1.totalCost }
    let count = Double(records.count)
    let history = range == .all ? data.settings.initialSnapshot?.historicalFuelTotalCost ?? 0 : 0
    if let last = records.last, liters > 0 {
      JournalPlot(fills: records)
      VStack(alignment: .leading, spacing: 14) {
        SectionTitle(title: range.label + " · 购油账", systemImage: "fuelpump")
        Text(Format.money(spend)).font(.system(.largeTitle, design: .serif))
        Text("\(records.count) 次加油 · 共购入 " + Format.fuel(liters))
          .font(.footnote).foregroundStyle(.secondary)
        Divider()
        StatRow(title: "平均加油量", value: Format.fuel(liters / count))
        StatRow(title: "平均单次支出", value: Format.money(spend / count))
        StatRow(title: "末次成交价", value: Format.fuelPrice(last.pricePerLiter))
        StatRow(title: "按末次单价购一整箱", value: Format.money(last.pricePerLiter * data.settings.tankCapacity))
        Text("按付款日统计支出，行驶油费按消耗量估算。").font(.footnote).foregroundStyle(.secondary)
      }.page()
    } else {
      ContentUnavailableView("本期还没有加油记录", systemImage: "fuelpump")
    }
    if history > 0 {
      StatRow(title: "累计购油（含建档前）", value: Format.money(spend + history)).page()
    }
  }
}

/// Anchors a scaled-to-fill header image at 75% of its height, so the
/// crop keeps the lower part of the artwork in view.
private struct FocalThreeQuartersAlignment: AlignmentID {
  static func defaultValue(in context: ViewDimensions) -> CGFloat {
    context.height * 0.75
  }
}

private extension VerticalAlignment {
  static let focalThreeQuarters = VerticalAlignment(FocalThreeQuartersAlignment.self)
}

private extension View {
  func page() -> some View {
    self.padding(20)
      .frame(maxWidth: .infinity, alignment: .leading)
      .foregroundStyle(Color.journalInk)
      .background(PaperStock())
      .clipShape(TornPaper())
      .shadow(color: .black.opacity(0.09), radius: 5, y: 3)
      .environment(\.colorScheme, .light)
  }
}

private struct JournalPlot: View {
  private struct Sample: Identifiable {
    let id: Int
    let date: String
    let value: Double
    let trend: Double?
    let detail: String
  }
  private let samples: [Sample]
  private let title: String
  private let unit: String
  private let average: Double
  private let bars: Bool
  private let ink = Color(red: 0.075, green: 0.37, blue: 0.345)
  private let seal = Color(red: 0.72, green: 0.25, blue: 0.12)
  @State private var selection: Double?

  init(trips: [TripRecord], cost: Bool) {
    let stats = Statistics.tripStats(trips)
    bars = cost
    title = cost ? "百公里油费" : "综合油耗"
    unit = cost ? "元 / 100 km" : "L / 100 km"
    average = cost ? 100 * stats.costPerKm : stats.averageConsumption
    samples = trips.enumerated().map { i, trip in
      Sample(id: i, date: trip.date,
             value: cost ? 100 * trip.cost / trip.distance : trip.fuelConsumption,
             trend: cost ? nil : Statistics.rollingAverage(trips, index: i),
             detail: Format.kilometers(trip.distance) + " · " + Format.money(trip.cost))
    }
  }

  init(fills: [FuelRecord]) {
    bars = false
    title = "购油均价"
    unit = "元 / L"
    average = fills.reduce(0) { $0 + $1.totalCost } / fills.reduce(0) { $0 + $1.fuelAdded }
    samples = fills.enumerated().map { i, fill in
      Sample(id: i, date: fill.date, value: fill.pricePerLiter, trend: nil,
             detail: Format.fuel(fill.fuelAdded) + " · " + Format.money(fill.totalCost))
    }
  }

  var body: some View {
    let index = min(max(Int((selection ?? Double(samples.count - 1)).rounded()), 0), samples.count - 1)
    if samples.indices.contains(index) {
      let point = samples[index]
      VStack(alignment: .leading, spacing: 11) {
        HStack {
          Text(title).font(.system(.headline, design: .serif))
          Spacer()
          Text("共 \(samples.count) 笔").font(.caption)
        }
        HStack(alignment: .firstTextBaseline) {
          Text(String(format: "%.2f", average)).font(.custom("Baskerville", size: 42))
          Text(unit).font(.caption)
        }
        Text(point.trend == nil ? "朱红虚线为加权均值" : "浅色为单次 · 墨绿为近 5 次综合油耗 · 红虚线为均值")
          .font(.caption).foregroundStyle(.secondary)
        plot(index)
        Divider()
        HStack {
          Text(Format.dateTime(isoString: point.date))
          Spacer()
          Text(String(format: "%.2f ", point.value) + unit).foregroundStyle(seal)
        }.font(.footnote.monospacedDigit().bold())
        Text(point.detail + (point.trend.map { " · 近 5 次 " + Format.fuelConsumption($0) } ?? ""))
          .font(.caption)
        Text("按记录顺序排列 · 拖动查看每笔明细").font(.caption2).foregroundStyle(.secondary)
      }.page()
    }
  }

  private func plot(_ index: Int) -> some View {
    Chart {
      ForEach(samples) { point in
        if bars {
          BarMark(x: .value("序号", Double(point.id)), y: .value(unit, point.value),
                  width: .fixed(max(1, min(24, 190 / CGFloat(samples.count)))))
            .foregroundStyle(point.id == index ? seal : ink.opacity(0.7)).cornerRadius(3)
        } else {
          LineMark(x: .value("序号", Double(point.id)), y: .value(unit, point.value),
                   series: .value("系列", "单笔"))
            .foregroundStyle(ink.opacity(point.trend == nil ? 1 : 0.35))
            .lineStyle(StrokeStyle(lineWidth: point.trend == nil ? 2.4 : 1.4))
          if let trend = point.trend {
            LineMark(x: .value("序号", Double(point.id)), y: .value("滚动油耗", trend),
                     series: .value("系列", "综合"))
              .foregroundStyle(ink)
              .lineStyle(StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
          }
          if samples.count < 35 || point.id == index {
            PointMark(x: .value("序号", Double(point.id)), y: .value(unit, point.value))
              .symbolSize(point.id == index ? 64 : 14)
              .foregroundStyle(point.id == index ? seal : ink.opacity(0.5))
          }
        }
      }
      RuleMark(y: .value("均值", average)).foregroundStyle(seal)
        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
      RuleMark(x: .value("选中", Double(index))).foregroundStyle(seal.opacity(0.4))
    }
    .chartXScale(domain: -0.5...(Double(samples.count) - 0.5))
    .chartYScale(domain: .automatic(includesZero: bars))
    .chartXSelection(value: $selection)
    .chartYAxis {
      AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) {
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
        AxisValueLabel()
      }
    }
    .chartXAxis {
      AxisMarks(values: ticks) { axis in
        if let x = axis.as(Double.self), samples.indices.contains(Int(x)) {
          AxisValueLabel { Text(Format.shortDate(isoString: samples[Int(x)].date)) }
        }
      }
    }
    .frame(height: 165)
  }

  private var ticks: [Double] {
    let n = samples.count - 1
    return Array(Set([0, n / 2, n])).sorted().map { Double($0) }
  }
}

private struct CostReview: View {
  let trips: [TripRecord]

  private func change(_ value: Double) -> String {
    if abs(value) < 0.005 { return "持平" }
    return (value > 0 ? "多 " : "少 ") + Format.money(abs(value))
  }

  var body: some View {
    let stats = Statistics.tripStats(trips)
    VStack(alignment: .leading, spacing: 14) {
      SectionTitle(title: "每跑 100 公里", systemImage: "road.lanes")
      if stats.cost > 0 {
        Text(Format.money(stats.costPerKm * 100))
          .font(.system(.largeTitle, design: .serif)).monospacedDigit()
          .foregroundStyle(Color.journalInk)
        Text("所选范围内 \(stats.count) 次行驶 · \(Format.kilometers(stats.distance)) · 不含初始基线")
          .font(.caption).foregroundStyle(.secondary)
        if let result = RunningCostChange(ascending: trips) {
          Divider()
          Text("最近 \(result.recent.count) 次比此前 \(result.earlier.count) 次每百公里\(change(result.difference))")
            .font(.headline)
          let ceiling = max(result.earlier.costPerKm, result.recent.costPerKm)
          comparison("此前", result.earlier, ceiling, .secondary)
          comparison("最近", result.recent, ceiling, .teal)
          StatRow(title: "油耗变化影响", value: change(result.consumptionEffect))
          StatRow(title: "用油单价影响", value: change(result.priceEffect))
          Text("按两组平均单价计算油耗影响，按两组平均油耗计算单价影响。单价来自油箱混合成本，短途读数可能波动。")
            .font(.footnote).foregroundStyle(.secondary)
        } else {
          Text("至少 6 次行驶后，比较最近两组的油耗和用油单价。每组 3–5 次，需满 50 km 且有耗油和费用。")
            .font(.footnote).foregroundStyle(.secondary)
        }
        if stats.averageConsumption >= 0.5 {
          Divider()
          StatRow(title: "若百公里少用 0.5 L，每千公里可省",
                  value: Format.money(5 * stats.cost / stats.fuelUsed))
        }
      } else {
        Text("有行驶里程和用油费用后即可估算。").foregroundStyle(.secondary)
      }
    }
    .page()
  }

  private func comparison(_ name: String, _ stats: TripStats, _ ceiling: Double, _ tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      StatRow(title: name + " · " + Format.kilometers(stats.distance),
              value: Format.money(stats.costPerKm * 100))
      ProgressView(value: stats.costPerKm, total: ceiling).tint(tint)
        .accessibilityHidden(true)
      Text(Format.fuelConsumption(stats.averageConsumption) + " × " + Format.fuelPrice(stats.cost / stats.fuelUsed))
        .font(.caption).foregroundStyle(.secondary)
    }
  }
}
