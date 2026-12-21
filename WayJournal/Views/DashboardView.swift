import SwiftUI

struct DashboardView: View {
  @Environment(JournalStore.self) private var journal
  @Binding var selectedTab: AppTab
  @State private var isAddVehiclePresented = false

  private var data: WayJournalData { journal.data }
  private var latestTrip: TripRecord? {
    FuelCalculation.latestTrip(data.trips)
  }
  private var latestFuel: FuelRecord? {
    FuelCalculation.latestFuelRecord(data.fuelRecords)
  }

  @Environment(BackgroundStore.self) private var background
  @AppStorage("journalCover") private var cover = "auto"
  @State private var showDetails = false
  @State private var receipt: TravelReceipt?
  @State private var showAlbum = false
  @Environment(\.verticalSizeClass) private var verticalSize

  var body: some View {
    let figures = DashboardFigures.compute(data: data)
    TimelineView(.everyMinute) { tick in
      let scene = RoadScene(rawValue: cover) ?? .cover(at: tick.date)
      let ink = background.resolvedTextColor ?? (scene == .moon ? Color.white : Color.journalInk)
      GeometryReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            HStack {
              VehicleSignature(name: data.settings.carName, size: 30)
                .foregroundStyle(ink)
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
              Spacer()
              vehicleMenu
            }
            Button {
              showDetails = true
            } label: {
              rangeLabel(figures, ink: ink)
                .foregroundStyle(ink)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("查看车辆详情、本月摘要和驾驶热力图")
            Spacer(minLength: 20)
            lastReceipt(figures)
          }
          .padding(.horizontal, 22)
          .padding(.top, 10)
          .padding(.bottom, 12)
          .frame(maxWidth: 620, minHeight: proxy.size.height, alignment: .topLeading)
          .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
      }
      .background {
        if background.hasImage {
          Color.clear.journalBackground()
        } else {
          RoadArtwork(scene: scene)
            .ignoresSafeArea()
        }
      }
    }
    .sheet(isPresented: $isAddVehiclePresented) { AddVehicleSheet() }
    .sheet(isPresented: $showDetails) {
      NavigationStack {
        ScrollView {
          VStack(spacing: Design.cardSpacing) {
            heroCard(figures)
            insightCard(figures)
            monthSummaryCard(figures)
            latestTripCard(figures)
            if figures.latestDrivingTrip != nil { heatmapCard }
            latestFuelCard
          }
          .padding()
        }
        .journalBackground()
        .navigationTitle(data.settings.carName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button("完成") { showDetails = false }
          }
        }
      }
    }
    .fullScreenCover(item: $receipt) { ReceiptView(ticket: $0) }
    .sheet(isPresented: $showAlbum) { ReceiptAlbum() }
  }

  private func rangeLabel(_ figures: DashboardFigures, ink: Color) -> some View {
    let compact = verticalSize == .compact
    let hasRecord = !data.trips.isEmpty || !data.fuelRecords.isEmpty
    return VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 6) {
        Text("预计续航")
        Image(systemName: "chevron.right").font(.caption2.bold())
      }
      .font(.system(.headline, design: .serif))
      HStack(alignment: .firstTextBaseline, spacing: 10) {
        Text(figures.rangeConsumption > 0 ? String(format: "%.0f", figures.estimatedRange) : "—")
          .font(.custom("Baskerville-Italic", fixedSize: compact ? 60 : 86))
          .contentTransition(.numericText(value: figures.estimatedRange))
        Text("km").font(.custom("Baskerville-Italic", size: 28, relativeTo: .title))
      }
      .lineLimit(1)
      .minimumScaleFactor(0.55)
      if hasRecord {
        HStack(spacing: 10) {
          Image(systemName: "fuelpump")
          Text(Format.editableNumber(figures.currentFuelRemaining) + " L · \(figures.fuelPercent)%")
            .font(.system(.title3, design: .serif)).monospacedDigit()
        }
        ProgressView(value: figures.fuelProgress)
          .tint(ink).frame(width: 152).padding(.top, 4)
          .accessibilityHidden(true)
        if figures.lowRangeAlert || figures.hasConsumptionAlert {
          Label(figures.lowRangeAlert ? "建议加油" : "近期油耗偏高", systemImage: "exclamationmark.circle")
            .font(.footnote.bold()).padding(.top, 5)
        }
      } else {
        Text("记录初始里程，开启第一程").font(.subheadline)
      }
    }
    .padding(.top, compact ? 0 : 12)
  }

  private func lastReceipt(_ figures: DashboardFigures) -> some View {
    Button {
      if let last = figures.latestDrivingTrip {
        receipt = TicketBook(data: data, includePeriods: false).trips.first { $0.id == last.id }
      } else {
        selectedTab = .record
      }
    } label: {
      HStack(spacing: 9) {
        if let last = figures.latestDrivingTrip {
          Image(systemName: "doc.text").font(.title3)
          ViewThatFits(in: .horizontal) {
            HStack {
              Text("上次行程")
              Spacer()
              Text(Format.kilometers(last.distance))
              Text(Format.money(last.cost))
            }
            VStack(alignment: .leading) {
              Text("上次行程")
              Text(Format.kilometers(last.distance) + " · " + Format.money(last.cost))
                .font(.footnote)
            }
          }
        } else {
          Label(latestTrip == nil ? "录入初始数据" : "记录第一趟行程", systemImage: "plus")
          Spacer()
        }
        Image(systemName: "chevron.right").font(.caption.bold())
      }
      .font(.system(.body, design: .serif))
      .padding(.horizontal, 8)
      .frame(maxWidth: .infinity, minHeight: 42)
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 14).padding(.vertical, 7)
    .foregroundStyle(Color.white)
    .glassEffect(.clear.tint(.black.opacity(0.32)).interactive(), in: .capsule)
    .shadow(color: .black.opacity(0.16), radius: 9, y: 5)
  }

  private var vehicleMenu: some View {
    Menu {
      Button("车辆详情", systemImage: "gauge.with.dots.needle.50percent") { showDetails = true }
      Button("行程票夹", systemImage: "ticket") { showAlbum = true }
      Divider()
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
      Image(systemName: "car")
        .frame(width: 44, height: 44)
        .glassEffect(.clear.interactive(), in: .circle)
        .shadow(color: .black.opacity(0.12), radius: 5, y: 3)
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
