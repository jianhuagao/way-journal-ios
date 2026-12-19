import SwiftUI

struct DashboardView: View {
  @Environment(JournalStore.self) private var journal
  @Binding var selectedTab: AppTab
  @State private var appeared = false
  @State private var isAddVehiclePresented = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var data: WayJournalData { journal.data }
  private var latestTrip: TripRecord? {
    FuelCalculation.latestTrip(data.trips)
  }
  private var latestFuel: FuelRecord? {
    FuelCalculation.latestFuelRecord(data.fuelRecords)
  }

  var body: some View {
    let figures = DashboardFigures.compute(data: data)
    NavigationStack {
      ScrollView {
        VStack(spacing: Design.cardSpacing) {
          heroCard(figures)
            .staggeredEntrance(index: 0, appeared: appeared)
          latestTripCard(figures)
            .staggeredEntrance(index: 1, appeared: appeared)
          if figures.latestDrivingTrip != nil {
            heatmapCard
              .staggeredEntrance(index: 2, appeared: appeared)
          }
          recordCallToAction
            .staggeredEntrance(index: 3, appeared: appeared)
          monthSummaryCard(figures)
            .staggeredEntrance(index: 4, appeared: appeared)
          latestFuelCard
            .staggeredEntrance(index: 5, appeared: appeared)
          insightCard(figures)
            .staggeredEntrance(index: 6, appeared: appeared)
          if data.trips.isEmpty && data.fuelRecords.isEmpty {
            EmptyStateView(
              systemImage: "car.side",
              title: "还没有车辆状态",
              message: "先在“记录”里录入第一条车辆状态，之后每次行驶结束再补一条。"
            )
            .staggeredEntrance(index: 7, appeared: appeared)
          }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
      }
      .journalBackground()
      .navigationTitle("概览")
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          vehicleMenu
        }
      }
      .onAppear { appeared = true }
      .sheet(isPresented: $isAddVehiclePresented) {
        AddVehicleSheet()
      }
    }
  }

  private var vehicleMenu: some View {
    Menu {
      ForEach(journal.store.vehicles, id: \.settings.id) { vehicle in
        Button {
          journal.switchVehicle(id: vehicle.settings.id)
        } label: {
          if vehicle.settings.id == journal.store.activeVehicleID {
            Label(vehicle.settings.carName, systemImage: "checkmark")
          } else {
            Text(vehicle.settings.carName)
          }
        }
      }
      Divider()
      Button {
        isAddVehiclePresented = true
      } label: {
        Label("新增车辆", systemImage: "plus")
      }
    } label: {
      Label(data.settings.carName, systemImage: "car.side")
        .lineLimit(1)
    }
    .accessibilityLabel("切换车辆，当前 \(data.settings.carName)")
  }

  private func heroCard(_ figures: DashboardFigures) -> some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text(data.settings.carName)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
          Text(
            figures.estimatedRange > 0
              ? "\(Int(figures.estimatedRange.rounded())) km"
              : "--"
          )
          .font(
            .system(size: 44, weight: .semibold, design: .rounded)
              .monospacedDigit()
          )
          .contentTransition(
            .numericText(value: figures.estimatedRange)
          )
          .lineLimit(1)
          .minimumScaleFactor(0.6)
          Text("预计可行驶里程")
            .font(.subheadline)
            .foregroundStyle(.secondary)
          Text(
            "基于剩余 \(Format.fuel(figures.currentFuelRemaining)) 和\(figures.rangeConsumptionBasis)\(figures.rangeConsumption > 0 ? " \(Format.fuelConsumption(figures.rangeConsumption))" : "")估算"
          )
          .font(.caption)
          .foregroundStyle(.tertiary)
        }
        Spacer(minLength: 8)
        StatusPill(
          label: figures.lowRangeAlert
            ? "建议加油"
            : latestTrip != nil
              ? figures.rangeConfidence : "尚未建档",
          tint: figures.lowRangeAlert ? .orange : .accentColor)
      }

      VStack(spacing: 7) {
        HStack {
          Text("油箱剩余")
            .font(.subheadline)
            .foregroundStyle(.secondary)
          Spacer()
          Text(
            "\(figures.fuelPercent)% · \(figures.tankAveragePrice > 0 ? Format.money(figures.tankAveragePrice) : "--")"
          )
          .font(.subheadline.monospacedDigit())
          .foregroundStyle(.secondary)
          .contentTransition(.numericText())
        }
        SegmentedFuelBar(progress: figures.fuelProgress)
      }

      LazyVGrid(
        columns: [
          GridItem(.adaptive(minimum: 140), spacing: 12)
        ],
        spacing: 12
      ) {
        MetricView(
          title: "总里程",
          value: figures.currentOdometer > 0
            ? Format.kilometers(figures.currentOdometer) : "--")
        MetricView(
          title: "剩余油量",
          value: Format.fuel(figures.currentFuelRemaining))
        MetricView(
          title: "预计加满",
          value: figures.tankAveragePrice > 0
            ? Format.money(figures.estimatedRefillCost) : "--")
        MetricView(
          title: "按余油价估算百公里",
          value: figures.rangeConsumption > 0 && figures.tankAveragePrice > 0
            ? Format.money(figures.rangeConsumption * figures.tankAveragePrice) : "--")
      }

      Text(
        "上次记录：\(figures.latestDrivingTrip.map { "\(Format.relativeRecordTime(isoString: $0.date)) · 距前次 \(Format.kilometers($0.distance))" } ?? "暂无行驶记录")"
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)
    }
    .padding(20)
    .glassEffect(
      .regular,
      in: RoundedRectangle(
        cornerRadius: 28, style: .continuous)
    )
    .accessibilityElement(children: .contain)
  }

  private func latestTripCard(_ figures: DashboardFigures) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        SectionTitle(title: "最近一次行驶", systemImage: "clock")
        Spacer()
        StatusPill(
          label: Format.relativeRecordTime(
            isoString: figures.latestDrivingTrip?.date))
      }
      if let trip = figures.latestDrivingTrip {
        LazyVGrid(
          columns: [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
          ],
          spacing: 12
        ) {
          MetricView(
            title: "行驶里程",
            value: Format.kilometers(trip.distance))
          MetricView(
            title: "平均油耗",
            value: Format.fuelConsumption(trip.fuelConsumption))
          MetricView(
            title: "本次耗油", value: Format.fuel(trip.fuelUsed))
          MetricView(
            title: "估算油费", value: Format.money(trip.cost))
          MetricView(
            title: "每公里成本",
            value: Format.costPerKm(
              trip.distance > 0
                ? trip.cost / trip.distance : 0))
          MetricView(
            title: "记录时间",
            value: Format.monthDay(isoString: trip.date))
        }
      } else {
        Text("暂无行驶记录，完成初始数据后再记录一次行程即可。")
          .font(.subheadline)
          .foregroundStyle(.secondary)
      }
    }
    .padding(20)
    .cardSurface()
  }

  private var heatmapCard: some View {
    let drivingCount = data.trips.filter { $0.distance > 0 }.count
    return VStack(alignment: .leading, spacing: 14) {
      HStack {
        SectionTitle(
          title: "近期驾驶热力", systemImage: "calendar")
        Spacer()
        Text("\(drivingCount) 次行驶")
          .font(.caption.monospacedDigit())
          .foregroundStyle(.secondary)
      }
      DrivingHeatmap(trips: data.trips.filter { $0.distance > 0 })
    }
    .padding(20)
    .cardSurface()
  }

  private var recordCallToAction: some View {
    Button {
      withAnimation(Design.spring(reduceMotion: reduceMotion)) {
        selectedTab = .record
      }
    } label: {
      HStack(spacing: 14) {
        Image(systemName: "plus.circle.fill")
          .font(.title)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(latestTrip != nil ? "记录一次行程" : "录入初始数据")
            .font(.headline)
          Text(
            latestTrip != nil
              ? "里程、油量、加油情况" : "里程、油量、历史油费"
          )
          .font(.subheadline)
          .foregroundStyle(.secondary)
        }
        Spacer()
        Image(systemName: "chevron.right")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
      .padding(18)
      .frame(maxWidth: .infinity, alignment: .leading)
      .glassEffect(
        .regular.interactive(),
        in: RoundedRectangle(
          cornerRadius: 26, style: .continuous))
    }
    .buttonStyle(PressableButtonStyle())
    .accessibilityHint("打开记录页")
  }

  private func monthSummaryCard(_ figures: DashboardFigures) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      SectionTitle(title: "本月摘要", systemImage: "calendar")
      StatRow(
        title: "行驶里程",
        value: Format.kilometers(figures.monthStats.distance))
      StatRow(
        title: "平均油耗",
        value: Format.fuelConsumption(
          figures.monthStats.averageConsumption))
      StatRow(
        title: "估算油费",
        value: Format.money(figures.monthStats.cost))
      StatRow(
        title: "每公里成本",
        value: Format.costPerKm(figures.monthStats.costPerKm))
      Divider()
      StatRow(
        title: "里程较上月同期",
        value: Format.distanceDeltaText(
          current: figures.monthStats.distance,
          previous: figures.previousMonthStats.distance))
      StatRow(
        title: "油耗较上月同期",
        value: Format.consumptionComparisonText(
          current: figures.monthStats.averageConsumption,
          previous: figures.previousMonthStats.averageConsumption))
      StatRow(
        title: "油费较上月同期",
        value: Format.percentComparisonText(
          current: figures.monthStats.cost,
          previous: figures.previousMonthStats.cost))
    }
    .padding(20)
    .cardSurface()
  }

  private var latestFuelCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      SectionTitle(title: "最近加油", systemImage: "fuelpump")
      StatRow(
        title: "加油量",
        value: latestFuel.map { Format.fuel($0.fuelAdded) } ?? "--")
      StatRow(
        title: "油价",
        value: latestFuel.map {
          Format.fuelPrice($0.pricePerLiter)
        } ?? "--")
      StatRow(
        title: "金额",
        value: latestFuel.map { Format.money($0.totalCost) } ?? "--")
      StatRow(
        title: "距今",
        value: latestFuel.map {
          "\(Statistics.daysSince(isoString: $0.date)) 天"
        } ?? "--")
    }
    .padding(20)
    .cardSurface()
  }

  private func insightCard(_ figures: DashboardFigures) -> some View {
    let alert = figures.lowRangeAlert || figures.hasConsumptionAlert
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        SectionTitle(
          title: "提醒",
          systemImage: alert
            ? "exclamationmark.triangle" : "gauge")
        Spacer()
        StatusPill(
          label: figures.lowRangeAlert
            ? "续航偏低"
            : figures.hasConsumptionAlert ? "油耗偏高" : "暂无异常",
          tint: alert ? .orange : .accentColor)
      }
      Text(insightText(figures))
        .font(.subheadline)
        .foregroundStyle(.secondary)
    }
    .padding(20)
    .cardSurface()
  }

  private func insightText(_ figures: DashboardFigures) -> String {
    if figures.lowRangeAlert && figures.currentFuelRemaining == 0 { return "记录显示余油为零，请核对油量并及时加油。" }
    if figures.lowRangeAlert {
      return
        "预计续航 \(Int(figures.estimatedRange.rounded())) km。基于剩余 \(Format.fuel(figures.currentFuelRemaining)) 和\(figures.rangeConsumptionBasis) \(Format.fuelConsumption(figures.rangeConsumption))估算，可以安排加油。"
    }
    if figures.hasConsumptionAlert {
      return "最近油耗比此前最多 5 次综合油耗高 \(Format.deltaPercentText(figures.latestConsumptionDeltaRatio))。"
    }
    return "更完整的趋势、成本和加油分析放在“分析”页。"
  }
}

// MARK: - Driving heatmap

struct DrivingHeatmap: View {
  var trips: [TripRecord]
  @State private var selectedDay: Statistics.HeatmapDay?

  private var days: [Statistics.HeatmapDay] {
    Statistics.heatmapDays(trips: trips)
  }

  var body: some View {
    let allDays = days
    let maxDistance = allDays.map(\.distance).max() ?? 0
    VStack(alignment: .leading, spacing: 10) {
      GeometryReader { proxy in
        let columns = 53
        let spacing: CGFloat = 2
        let cell = max(
          (proxy.size.width - spacing * CGFloat(columns - 1))
            / CGFloat(columns),
          2)
        LazyHGrid(
          rows: Array(
            repeating: GridItem(.fixed(cell), spacing: spacing),
            count: 7),
          spacing: spacing
        ) {
          ForEach(allDays) { day in
            RoundedRectangle(cornerRadius: 2)
              .fill(color(distance: day.distance, max: maxDistance))
              .frame(width: cell, height: cell)
              .onTapGesture { selectedDay = day }
          }
        }
      }
      .frame(height: 92)
      .accessibilityElement()
      .accessibilityLabel("近 12 个月驾驶热力图")
      .accessibilityValue(
        "共行驶 \(Format.kilometers(allDays.reduce(0) { $0 + $1.distance }))")

      HStack {
        Text(
          selectedDay.map {
            "\(Format.dateTime($0.date)) · \(Format.kilometers($0.distance))"
          } ?? "近 12 个月"
        )
        .font(.caption.monospacedDigit())
        .foregroundStyle(.secondary)
        .contentTransition(.numericText())
        Spacer()
        HStack(spacing: 4) {
          Text("少")
          ForEach([0.0, 0.18, 0.35, 0.6, 0.9], id: \.self) {
            ratio in
            RoundedRectangle(cornerRadius: 2)
              .fill(color(distance: ratio, max: 1))
              .frame(width: 11, height: 11)
          }
          Text("多")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      }
    }
  }

  private func color(distance: Double, max maxValue: Double) -> Color {
    guard distance > 0, maxValue > 0 else {
      return Color.primary.opacity(0.08)
    }
    let ratio = min(distance / maxValue, 1)
    if ratio > 0.75 { return Color.accentColor.opacity(0.95) }
    if ratio > 0.45 { return Color.accentColor.opacity(0.68) }
    if ratio > 0.2 { return Color.accentColor.opacity(0.42) }
    return Color.accentColor.opacity(0.22)
  }
}
