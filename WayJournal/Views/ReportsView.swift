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
      case .efficiency: "油耗"
      case .fuel: "加油"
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
      .navigationTitle("统计报表")
      .onAppear { appeared = true }
    }
  }

  private var controlsCard: some View {
    VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 8) {
        SectionTitle(title: "统计范围", systemImage: "calendar")
        Picker("统计范围", selection: $range) {
          ForEach(ReportRange.allCases, id: \.self) { option in
            Text(option.label).tag(option)
          }
        }
        .pickerStyle(.segmented)
      }
      VStack(alignment: .leading, spacing: 8) {
        SectionTitle(title: "分析焦点", systemImage: "chart.bar")
        Picker("分析焦点", selection: $focus) {
          ForEach(Focus.allCases, id: \.self) { option in
            Text(option.label).tag(option)
          }
        }
        .pickerStyle(.segmented)
      }
      Text("\(range.label) · 行驶、油耗与油价变化")
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .padding(20)
    .cardSurface()
  }

  // MARK: Efficiency

  @ViewBuilder
  private var efficiencyContent: some View {
    let trips = orderedTrips.filter { $0.distance > 0 }
    let snapshot = data.settings.initialSnapshot
    if trips.isEmpty && !(range == .all && snapshot != nil) {
      EmptyStateView(
        systemImage: "chart.bar",
        title: "暂无可统计行程",
        message: "完成初始数据后，再记录至少一条真实行程即可生成报表。")
    } else {
      // All-time totals include the initial baseline (odometer and
      // historical fuel cost); period ranges never do.
      let stats =
        range == .all
        ? Statistics.lifetimeStats(data)
        : Statistics.tripStats(trips)
      // Keep rates consistent with the detailed driving sample.
      let recordedStats = Statistics.tripStats(trips)
      let includesBaseline = range == .all && snapshot != nil
      CostReview(trips: trips)

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
        spacing: 12
      ) {
        MetricView(
          title: includesBaseline ? "总里程（含初始）" : "行驶里程",
          value: Format.kilometers(stats.distance))
        MetricView(
          title: "记录平均油耗",
          value: trips.isEmpty ? "--" : Format.fuelConsumption(recordedStats.averageConsumption))
        MetricView(
          title: includesBaseline ? "油费（含历史）" : "估算油费",
          value: Format.money(stats.cost))
        MetricView(
          title: "记录每公里成本",
          value: Format.costPerKm(recordedStats.costPerKm))
      }
      .staggeredEntrance(index: 1, appeared: appeared)

      if range != .all, let snapshot,
        let initial = Statistics.initialTrip(data),
        Statistics.isInReportRange(isoString: initial.date, range: range)
      {
        HStack(spacing: 10) {
          Image(systemName: "flag.checkered")
            .foregroundStyle(.secondary)
          Text(
            "初始基线（\(Format.shortDate(isoString: initial.date))，里程 \(Format.kilometers(snapshot.odometer))，历史油费 \(Format.money(snapshot.historicalFuelTotalCost))）只计入「全部」，不计入本期。"
          )
          .font(.footnote)
          .foregroundStyle(.secondary)
        }
        .padding(16)
        .cardSurface()
      }

      if !trips.isEmpty {
        ChartCard(
          title: "油耗趋势", subtitle: "单次油耗与近 5 次滚动均值"
        ) {
          ConsumptionChart(trips: trips)
        }
        .staggeredEntrance(index: 4, appeared: appeared)

        ChartCard(
          title: "成本趋势", subtitle: "每百公里油费（元） · 拖动查看单次花费"
        ) {
          CostChart(trips: trips)
        }
        .staggeredEntrance(index: 5, appeared: appeared)

      }
    }
  }

  // MARK: Fuel

  @ViewBuilder
  private var fuelContent: some View {
    let records = orderedFuelRecords
    let totalAdded = records.reduce(0) { $0 + $1.fuelAdded }
    let totalSpend = records.reduce(0) { $0 + $1.totalCost }
    let historicalSpend =
      range == .all
      ? (data.settings.initialSnapshot?.historicalFuelTotalCost ?? 0)
      : 0
    LazyVGrid(
      columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
      spacing: 12
    ) {
      MetricView(
        title: "平均加油量",
        value: records.isEmpty
          ? "--"
          : Format.fuel(totalAdded / Double(records.count)))
      MetricView(
        title: "平均单次花费",
        value: records.isEmpty
          ? "--"
          : Format.money(totalSpend / Double(records.count)))
      MetricView(
        title: historicalSpend > 0 ? "实际加油金额（含初始）" : "实际加油金额",
        value: Format.money(totalSpend + historicalSpend))
      MetricView(
        title: "加油次数", value: "\(records.count) 次")
    }
    .staggeredEntrance(index: 1, appeared: appeared)

    if totalAdded > 0, let last = records.last {
      let price = totalSpend / totalAdded
      VStack(alignment: .leading, spacing: 12) {
        SectionTitle(title: "购油成本", systemImage: "fuelpump")
        StatRow(title: "按升数加权均价", value: Format.fuelPrice(price))
        StatRow(title: "末次成交价", value: Format.fuelPrice(last.pricePerLiter))
        StatRow(title: "按末次单价购一整箱", value: Format.money(last.pricePerLiter * data.settings.tankCapacity))
        Text("共购入 \(Format.fuel(totalAdded))，不含初始历史金额。购油支出按付款日统计，行驶油费按实际消耗估算。")
          .font(.footnote).foregroundStyle(.secondary)
      }
      .padding(20)
      .cardSurface()
    }

    ChartCard(title: "加油趋势", subtitle: "成交单价（元/L） · 拖动查看升数与金额") {
      if records.isEmpty {
        Text("暂无加油记录")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, minHeight: 140)
      } else {
        FuelChart(records: records)
      }
    }
    .staggeredEntrance(index: 2, appeared: appeared)
  }
}

private struct ChartCard<Content: View>: View {
  var title: String
  var subtitle: String
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(.headline)
        Text(subtitle)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      content
    }
    .padding(20)
    .cardSurface()
  }
}

// MARK: - Charts

private struct TripPoint: Identifiable {
  var trip: TripRecord
  var date: Date
  var rolling: Double
  var id: String { trip.id }
}

private func tripPoints(_ trips: [TripRecord]) -> [TripPoint] {
  let driving = trips.filter { $0.distance > 0 }
  return driving.enumerated().compactMap { index, trip in
    guard let date = ISODate.parse(trip.date) else { return nil }
    return TripPoint(
      trip: trip, date: date,
      rolling: Statistics.rollingAverage(driving, index: index))
  }
}

private struct ConsumptionChart: View {
  var trips: [TripRecord]
  @State private var selectedDate: Date?

  var body: some View {
    let points = tripPoints(trips)
    let selected = selectedDate.flatMap { date in
      points.min {
        abs($0.date.timeIntervalSince(date))
          < abs($1.date.timeIntervalSince(date))
      }
    }
    Chart {
      ForEach(points) { point in
        LineMark(
          x: .value("日期", point.date),
          y: .value("单次油耗", point.trip.fuelConsumption),
          series: .value("系列", "单次油耗")
        )
        .foregroundStyle(Color.primary)
        .lineStyle(StrokeStyle(lineWidth: 2.5))
        .interpolationMethod(.linear)
        PointMark(
          x: .value("日期", point.date),
          y: .value("单次油耗", point.trip.fuelConsumption)
        )
        .foregroundStyle(Color.primary)
        .symbolSize(36)
        LineMark(
          x: .value("日期", point.date),
          y: .value("滚动均值", point.rolling),
          series: .value("系列", "滚动均值")
        )
        .foregroundStyle(Color.blue)
        .lineStyle(StrokeStyle(lineWidth: 2.5, dash: [6, 5]))
        .interpolationMethod(.linear)
      }
      if let selected {
        RuleMark(x: .value("日期", selected.date))
          .foregroundStyle(.secondary.opacity(0.5))
          .annotation(
            position: .top, alignment: .center,
            overflowResolution: .init(
              x: .fit(to: .chart), y: .disabled)
          ) {
            ChartAnnotation(
              title: Format.shortDate(
                isoString: selected.trip.date),
              lines: [
                "油耗 \(Format.fuelConsumption(selected.trip.fuelConsumption))",
                "滚动 \(Format.fuelConsumption(selected.rolling))",
              ])
          }
      }
    }
    .chartXSelection(value: $selectedDate)
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 5)) { _ in
        AxisGridLine()
        AxisValueLabel(format: .dateTime.month(.defaultDigits).day())
      }
    }
    .frame(height: 240)
    .accessibilityLabel("油耗趋势图")
    .accessibilityValue(
      points.last.map {
        "最近油耗 \(Format.fuelConsumption($0.trip.fuelConsumption))"
      } ?? "无数据")
  }
}

private struct CostChart: View {
  var trips: [TripRecord]
  @State private var selectedDate: Date?

  var body: some View {
    let points = tripPoints(trips)
    let selected = selectedDate.flatMap { date in
      points.min {
        abs($0.date.timeIntervalSince(date))
          < abs($1.date.timeIntervalSince(date))
      }
    }
    Chart {
      ForEach(points) { point in
        BarMark(
          x: .value("日期", point.date),
          y: .value("元/100 km", 100 * point.trip.cost / point.trip.distance)
        )
        .foregroundStyle(Color.teal.gradient)
        .cornerRadius(4)
      }
      if let selected {
        RuleMark(x: .value("日期", selected.date))
          .foregroundStyle(.secondary.opacity(0.5))
          .annotation(
            position: .top, alignment: .center,
            overflowResolution: .init(
              x: .fit(to: .chart), y: .disabled)
          ) {
            ChartAnnotation(
              title: Format.shortDate(
                isoString: selected.trip.date),
              lines: [
                "油费 \(Format.money(selected.trip.cost))",
                "每公里 \(Format.costPerKm(selected.trip.distance > 0 ? selected.trip.cost / selected.trip.distance : 0))",
              ])
          }
      }
    }
    .chartXSelection(value: $selectedDate)
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 5)) { _ in
        AxisGridLine()
        AxisValueLabel(format: .dateTime.month(.defaultDigits).day())
      }
    }
    .frame(height: 220)
    .accessibilityLabel("成本趋势图")
  }
}

private struct FuelChart: View {
  var records: [FuelRecord]
  @State private var selectedDate: Date?

  private struct Point: Identifiable {
    var record: FuelRecord
    var date: Date
    var id: String { record.id }
  }

  var body: some View {
    let points: [Point] = records.compactMap { record in
      ISODate.parse(record.date).map { Point(record: record, date: $0) }
    }
    let selected = selectedDate.flatMap { date in
      points.min {
        abs($0.date.timeIntervalSince(date))
          < abs($1.date.timeIntervalSince(date))
      }
    }
    Chart {
      ForEach(points) { point in
        LineMark(
          x: .value("日期", point.date),
          y: .value(
            "油价",
            point.record.pricePerLiter),
          series: .value("系列", "油价")
        )
        .foregroundStyle(Color.secondary)
        .lineStyle(StrokeStyle(lineWidth: 2.5))
        .interpolationMethod(.linear)
        PointMark(
          x: .value("日期", point.date),
          y: .value(
            "油价",
            point.record.pricePerLiter)
        )
        .foregroundStyle(Color.secondary)
        .symbolSize(32)
      }
      if let selected {
        RuleMark(x: .value("日期", selected.date))
          .foregroundStyle(.secondary.opacity(0.5))
          .annotation(
            position: .top, alignment: .center,
            overflowResolution: .init(
              x: .fit(to: .chart), y: .disabled)
          ) {
            ChartAnnotation(
              title: Format.shortDate(
                isoString: selected.record.date),
              lines: [
                "加油 \(Format.fuel(selected.record.fuelAdded))",
                "油价 \(Format.fuelPrice(selected.record.pricePerLiter))",
                "金额 \(Format.money(selected.record.totalCost))",
              ])
          }
      }
    }
    .chartXSelection(value: $selectedDate)
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 5)) { _ in
        AxisGridLine()
        AxisValueLabel(format: .dateTime.month(.defaultDigits).day())
      }
    }
    .frame(height: 220)
    .accessibilityLabel("加油趋势图")
  }
}

private struct ChartAnnotation: View {
  var title: String
  var lines: [String]

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
      ForEach(lines, id: \.self) { line in
        Text(line)
          .font(.caption.monospacedDigit())
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .glassEffect(
      .regular,
      in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
          .font(.largeTitle.bold()).monospacedDigit()
          .foregroundStyle(Color.teal)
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
    .padding(20)
    .cardSurface()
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
