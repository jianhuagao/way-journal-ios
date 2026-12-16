import Charts
import SwiftUI

struct ReportsView: View {
  @Environment(JournalStore.self) private var journal
  @State private var range: ReportRange = .month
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
    Statistics.filterTrips(
      Statistics.sortByDateAscending(
        visibleTrips, date: \.date, createdAt: \.createdAt),
      range: range)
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
    let trips = orderedTrips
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
      // Without a historical price the historical litres are unknown,
      // so average consumption stays on recorded trips only.
      let recordedStats = Statistics.tripStats(trips)
      let displayConsumption =
        range == .all && (snapshot?.historicalFuelTotalCost ?? 0) > 0
          && (snapshot?.historicalFuelPrice ?? 0) <= 0
        ? recordedStats.averageConsumption
        : stats.averageConsumption
      let latestDriving = trips.last { $0.distance > 0 }
      let referenceStats = Statistics.tripStats(
        Array(
          trips.reversed().filter {
            $0.distance > 0 && $0.id != latestDriving?.id
          }.prefix(5)))
      let deltaRatio: Double = {
        guard let latestDriving,
          referenceStats.averageConsumption > 0
        else { return 0 }
        return latestDriving.fuelConsumption
          / referenceStats.averageConsumption - 1
      }()

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
        spacing: 12
      ) {
        MetricView(
          title: "行驶里程",
          value: Format.kilometers(stats.distance), tint: .blue)
        MetricView(
          title: "平均油耗",
          value: Format.fuelConsumption(displayConsumption),
          tint: .green)
        MetricView(
          title: "估算油费",
          value: Format.money(stats.cost),
          tint: .purple)
        MetricView(
          title: "每公里成本",
          value: Format.costPerKm(stats.costPerKm), tint: .orange)
      }
      .staggeredEntrance(index: 1, appeared: appeared)

      VStack(alignment: .leading, spacing: 12) {
        SectionTitle(
          title: "油耗摘要", systemImage: "arrow.down.right")
        StatRow(
          title: "平均油耗",
          value: Format.fuelConsumption(displayConsumption))
        StatRow(
          title: "最近一次",
          value: latestDriving.map {
            Format.fuelConsumption($0.fuelConsumption)
          } ?? "--")
        StatRow(
          title: "近 5 次平均",
          value: referenceStats.averageConsumption > 0
            ? Format.fuelConsumption(
              referenceStats.averageConsumption)
            : "--")
        StatRow(
          title: "最近变化",
          value: referenceStats.averageConsumption > 0
            ? Format.deltaPercentText(deltaRatio) : "--")
      }
      .padding(20)
      .cardSurface()
      .staggeredEntrance(index: 2, appeared: appeared)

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
        bestWorstCard(trips: trips)
          .staggeredEntrance(index: 3, appeared: appeared)
      }

      if !trips.isEmpty {
        ChartCard(
          title: "油耗趋势", subtitle: "单次油耗与近 5 次滚动均值"
        ) {
          ConsumptionChart(trips: trips)
        }
        .staggeredEntrance(index: 4, appeared: appeared)

        ChartCard(
          title: "成本趋势", subtitle: "单次估算油费（柱）与每公里成本（线）"
        ) {
          CostChart(trips: trips)
        }
        .staggeredEntrance(index: 5, appeared: appeared)

        ChartCard(
          title: "近期分布", subtitle: "最近 10 条行驶记录的里程（柱）与油耗（线）"
        ) {
          RecentDistributionChart(trips: trips)
        }
        .staggeredEntrance(index: 6, appeared: appeared)
      }
    }
  }

  private func bestWorstCard(trips: [TripRecord]) -> some View {
    let best = Statistics.bestTrip(trips, byCostPerKm: false)
    let worst = Statistics.worstTrip(trips, byCostPerKm: false)
    return VStack(alignment: .leading, spacing: 14) {
      SectionTitle(
        title: "最好与最高", systemImage: "exclamationmark.triangle")
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
        spacing: 12
      ) {
        extremePanel(label: "最低油耗", trip: best)
        extremePanel(label: "最高油耗", trip: worst)
      }
    }
    .padding(20)
    .cardSurface()
  }

  private func extremePanel(label: String, trip: TripRecord?) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(label)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
      StatRow(
        title: "日期",
        value: trip.map { Format.shortDate(isoString: $0.date) }
          ?? "--")
      StatRow(
        title: "油耗",
        value: trip.map {
          Format.fuelConsumption($0.fuelConsumption)
        } ?? "--")
      StatRow(
        title: "里程",
        value: trip.map { Format.kilometers($0.distance) } ?? "--")
    }
    .padding(14)
    .background(
      .thinMaterial,
      in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
          : Format.fuel(totalAdded / Double(records.count)),
        tint: .green)
      MetricView(
        title: "平均单次花费",
        value: records.isEmpty
          ? "--"
          : Format.money(totalSpend / Double(records.count)),
        tint: .purple)
      MetricView(
        title: historicalSpend > 0 ? "实际加油金额（含初始）" : "实际加油金额",
        value: Format.money(totalSpend + historicalSpend),
        tint: .orange)
      MetricView(
        title: "加油次数", value: "\(records.count) 次", tint: .blue)
    }
    .staggeredEntrance(index: 1, appeared: appeared)

    ChartCard(title: "加油趋势", subtitle: "柱形为加油升数，折线为油价") {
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
  return trips.compactMap { trip in
    guard let date = ISODate.parse(trip.date) else { return nil }
    let index = driving.firstIndex { $0.id == trip.id }
    return TripPoint(
      trip: trip, date: date,
      rolling: index.map {
        Statistics.rollingAverage(driving, index: $0)
      } ?? 0)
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
        .interpolationMethod(.catmullRom)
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
        .interpolationMethod(.catmullRom)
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
    let maxCost = max(points.map(\.trip.cost).max() ?? 1, 1)
    let maxPerKm = max(
      points.map {
        $0.trip.distance > 0 ? $0.trip.cost / $0.trip.distance : 0
      }.max() ?? 1, 0.01)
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
          y: .value("油费", point.trip.cost)
        )
        .foregroundStyle(
          LinearGradient(
            colors: [.orange.opacity(0.85), .orange.opacity(0.25)],
            startPoint: .top, endPoint: .bottom)
        )
        .cornerRadius(5)
        LineMark(
          x: .value("日期", point.date),
          y: .value(
            "每公里（缩放）",
            (point.trip.distance > 0
              ? point.trip.cost / point.trip.distance : 0)
              / maxPerKm * maxCost),
          series: .value("系列", "每公里")
        )
        .foregroundStyle(Color.green)
        .lineStyle(StrokeStyle(lineWidth: 2.5))
        .interpolationMethod(.catmullRom)
        PointMark(
          x: .value("日期", point.date),
          y: .value(
            "每公里（缩放）",
            (point.trip.distance > 0
              ? point.trip.cost / point.trip.distance : 0)
              / maxPerKm * maxCost)
        )
        .foregroundStyle(Color.green)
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

private struct RecentDistributionChart: View {
  var trips: [TripRecord]
  @State private var selectedDate: Date?

  var body: some View {
    let recent = Array(trips.filter { $0.distance > 0 }.suffix(10))
    let points = tripPoints(recent)
    let maxDistance = max(points.map(\.trip.distance).max() ?? 1, 1)
    let maxConsumption = max(
      points.map(\.trip.fuelConsumption).max() ?? 1, 0.01)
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
          y: .value("行驶里程", point.trip.distance)
        )
        .foregroundStyle(
          LinearGradient(
            colors: [.blue.opacity(0.8), .blue.opacity(0.25)],
            startPoint: .top, endPoint: .bottom)
        )
        .cornerRadius(5)
        LineMark(
          x: .value("日期", point.date),
          y: .value(
            "油耗（缩放）",
            point.trip.fuelConsumption / maxConsumption
              * maxDistance),
          series: .value("系列", "单次油耗")
        )
        .foregroundStyle(Color.primary)
        .lineStyle(StrokeStyle(lineWidth: 2.5))
        .interpolationMethod(.catmullRom)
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
                "里程 \(Format.kilometers(selected.trip.distance))",
                "油耗 \(Format.fuelConsumption(selected.trip.fuelConsumption))",
                "油费 \(Format.money(selected.trip.cost))",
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
    .accessibilityLabel("近期分布图")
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
    let maxAdded = max(points.map(\.record.fuelAdded).max() ?? 1, 1)
    let maxPrice = max(points.map(\.record.pricePerLiter).max() ?? 1, 0.01)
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
          y: .value("加油量", point.record.fuelAdded)
        )
        .foregroundStyle(
          LinearGradient(
            colors: [.green.opacity(0.8), .green.opacity(0.25)],
            startPoint: .top, endPoint: .bottom)
        )
        .cornerRadius(5)
        LineMark(
          x: .value("日期", point.date),
          y: .value(
            "油价（缩放）",
            point.record.pricePerLiter / maxPrice * maxAdded),
          series: .value("系列", "油价")
        )
        .foregroundStyle(Color.secondary)
        .lineStyle(StrokeStyle(lineWidth: 2.5))
        .interpolationMethod(.catmullRom)
        PointMark(
          x: .value("日期", point.date),
          y: .value(
            "油价（缩放）",
            point.record.pricePerLiter / maxPrice * maxAdded)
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
