import SwiftUI

struct HistoryView: View {
  @Environment(JournalStore.self) private var journal
  @Binding var selectedTab: AppTab

  private enum Segment: String, CaseIterable {
    case book
    case trips
    case fuels

    var label: String {
      switch self {
      case .book: "行程手册"
      case .trips: "行程记录"
      case .fuels: "加油记录"
      }
    }
  }

  @State private var receipt: TravelReceipt?
  @State private var showAlbum = false
  @State private var segment: Segment = .book
  @State private var folded = Set<String>()
  @State private var expandedIDs: Set<String> = []
  @State private var tripPendingDelete: TripRecord?
  @State private var fuelPendingDelete: FuelRecord?
  @State private var tripBeingEdited: TripRecord?
  @State private var fuelBeingEdited: FuelRecord?
  @State private var isAddingFuel = false
  @State private var dateEditTarget: DateEditTarget?
  @State private var searchText = ""
  @State private var selectedMonth: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var data: WayJournalData { journal.data }
  /// All trips including the initial baseline, newest first.
  private var allTrips: [TripRecord] {
    Statistics.sortedTripsDescending(data.trips)
  }
  private var sortedFuel: [FuelRecord] {
    Statistics.sortedFuelDescending(data.fuelRecords)
  }
  /// Year-month keys present in the data, newest first.
  private var availableMonths: [String] {
    var keys = Set<String>()
    for iso in data.trips.map(\.date) + data.fuelRecords.map(\.date) {
      if let date = ISODate.parse(iso) {
        let parts = Calendar.current.dateComponents(
          [.year, .month], from: date)
        if let year = parts.year, let month = parts.month {
          keys.insert(String(format: "%04d-%02d", year, month))
        }
      }
    }
    return keys.sorted(by: >)
  }

  private func monthLabel(_ key: String) -> String {
    let parts = key.split(separator: "-")
    guard parts.count == 2, let month = Int(parts[1]) else {
      return key
    }
    return "\(parts[0])年\(month)月"
  }

  private func matchesMonth(_ iso: String) -> Bool {
    guard let selectedMonth,
      let date = ISODate.parse(iso)
    else { return selectedMonth == nil }
    let parts = Calendar.current.dateComponents(
      [.year, .month], from: date)
    guard let year = parts.year, let month = parts.month else {
      return false
    }
    return String(format: "%04d-%02d", year, month) == selectedMonth
  }

  private func matchesSearch(_ fields: [String]) -> Bool {
    let query = searchText.trimmingCharacters(
      in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return true }
    return fields.contains {
      $0.localizedCaseInsensitiveContains(query)
    }
  }

  private func dateSearchFields(_ iso: String) -> [String] {
    [
      Format.dateOnly(isoString: iso),
      Format.dateTime(isoString: iso),
      Format.monthDay(isoString: iso),
    ]
  }

  private var filteredTrips: [TripRecord] {
    allTrips.filter {
      matchesMonth($0.date)
        && matchesSearch([$0.note] + dateSearchFields($0.date))
    }
  }

  private var filteredFuel: [FuelRecord] {
    sortedFuel.filter {
      matchesMonth($0.date)
        && matchesSearch(
          [$0.station, $0.note] + dateSearchFields($0.date))
    }
  }

  private var latestTrip: TripRecord? {
    FuelCalculation.latestTrip(data.trips)
  }
  private var latestFuel: FuelRecord? {
    FuelCalculation.latestFuelRecord(data.fuelRecords)
  }

  var body: some View {
    NavigationStack {
      Group {
        if segment == .book {
          handbook
        } else if segment == .trips {
          tripList
        } else {
          fuelList
        }
      }
      .journalBackground()
      .toolbar(.hidden, for: .navigationBar)
      .sheet(isPresented: $showAlbum) { ReceiptAlbum() }
      .fullScreenCover(item: $receipt) { ReceiptView(ticket: $0) }
      .alert(
        "删除这条行程记录？",
        isPresented: Binding(
          get: { tripPendingDelete != nil },
          set: { if !$0 { tripPendingDelete = nil } })
      ) {
        Button("取消", role: .cancel) { tripPendingDelete = nil }
        Button("确认删除", role: .destructive) {
          if let tripPendingDelete {
            deleteTrip(tripPendingDelete)
          }
          tripPendingDelete = nil
        }
      } message: {
        Text(
          tripPendingDelete.map { isBaseline($0) } == true
            ? "删除后初始数据将被清除，且无法撤销。"
            : "关联的随行程加油记录也会一并删除，后续记录的里程、耗油和油费会自动重算，且无法撤销。")
      }
      .alert(
        "删除这条加油记录？",
        isPresented: Binding(
          get: { fuelPendingDelete != nil },
          set: { if !$0 { fuelPendingDelete = nil } })
      ) {
        Button("取消", role: .cancel) { fuelPendingDelete = nil }
        Button("确认删除", role: .destructive) {
          if let fuelPendingDelete {
            deleteFuel(fuelPendingDelete)
          }
          fuelPendingDelete = nil
        }
      } message: {
        Text("删除后，后续记录的耗油和油费会自动重算，且无法撤销。")
      }
      .sheet(item: $tripBeingEdited) { trip in
        RecordView(editingTrip: trip)
      }
      .sheet(item: $fuelBeingEdited) { record in
        FuelRecordEditor(editingRecord: record)
      }
      .sheet(isPresented: $isAddingFuel) {
        FuelRecordEditor()
      }
      .sheet(item: $dateEditTarget) { target in
        DateEditSheet(target: target)
      }
    }
  }

  private var journalHeader: some View {
    VStack(spacing: 12) {
      HStack {
        Text("行程手册").font(.system(.title2, design: .serif, weight: .semibold))
          .backgroundText().accessibilityAddTraits(.isHeader)
        Spacer()
        Button("票夹", systemImage: "ticket") { showAlbum = true }
        Button {
          if segment == .fuels { isAddingFuel = true } else { selectedTab = .record }
        } label: {
          Label(segment == .fuels ? "新增加油" : "新增行程", systemImage: "plus")
        }.labelStyle(.iconOnly)
      }.buttonStyle(.glass)
      Picker("记录类型", selection: $segment) {
        ForEach(Segment.allCases, id: \.self) { option in
          Text(option.label).tag(option)
        }
      }.pickerStyle(.segmented)
      filterBar
    }.padding(.top, 8)
  }

  private enum Entry: Identifiable {
    case drive(TripRecord)
    case fill(FuelRecord)
    var id: String {
      switch self {
      case .drive(let trip): "drive-" + trip.id
      case .fill(let fill): "fill-" + fill.id
      }
    }
    var date: String {
      switch self {
      case .drive(let trip): trip.date
      case .fill(let fill): fill.date
      }
    }
    var month: String { String(Format.dateOnly(isoString: date).prefix(7)) }
  }

  private var handbook: some View {
    let book = TicketBook(data: data)
    let tickets = Dictionary(book.trips.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    let fills = Dictionary(grouping: data.fuelRecords, by: { $0.relatedTripID })
    let trips = filteredTrips
    let ids = Set(trips.map(\.id))
    let items = trips.map(Entry.drive) + filteredFuel.filter { !ids.contains($0.relatedTripID ?? "") }.map(Entry.fill)
    let chapters = Dictionary(grouping: items, by: \.month)
    let volumes = Dictionary(grouping: chapters.keys, by: { String($0.prefix(4)) })
    let warnings = Statistics.consumptionAnomalyTexts(trips: Statistics.visibleTrips(data))
    let prices = Statistics.fuelPriceAnomalyTexts(records: data.fuelRecords)
    return ScrollView {
      LazyVStack(alignment: .leading, spacing: 14) {
        journalHeader
        if items.isEmpty {
          if data.trips.isEmpty && data.fuelRecords.isEmpty {
            ContentUnavailableView("手册还没有翻开", systemImage: "book", description: Text("记录初始里程，写下第一页。"))
          } else { noResultsView }
        }
        ForEach(volumes.keys.sorted(by: >), id: \.self) { year in
          if let volume = book.years.first(where: { $0.serial == year }) {
            Button { receipt = volume } label: {
              volumeCover(volume)
            }.buttonStyle(PressableButtonStyle())
          }
          ForEach((volumes[year] ?? []).sorted(by: >), id: \.self) { key in
            let monthly = book.months.first { $0.serial == key.replacingOccurrences(of: "-", with: ".") }
            chapterHeader(key, monthly)
            if !folded.contains(key) {
              ForEach((chapters[key] ?? []).sorted { ISODate.timeInterval($0.date) > ISODate.timeInterval($1.date) }) { entry in
                switch entry {
                case .drive(let trip):
                  if let ticket = tickets[trip.id] {
                    driveStub(ticket, fills: fills[trip.id] ?? [], warning: warnings[trip.id])
                  } else {
                    tripRow(trip, anomaly: warnings[trip.id])
                      .contextMenu { tripMenu(trip) }
                  }
                case .fill(let fill):
                  fuelStub(fill, warning: prices[fill.id])
                }
              }
            }
          }
        }
      }
      .frame(maxWidth: 650)
      .padding(.horizontal, 16).padding(.bottom, 30)
      .frame(maxWidth: .infinity)
    }.scrollDismissesKeyboard(.interactively)
  }

  private func volumeCover(_ volume: TravelReceipt) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("VOL. " + volume.serial + "    /    年度行车纪念册   ↗")
        .font(.caption.monospaced().bold())
      VehicleSignature(name: data.settings.carName, size: 31)
      Spacer()
      Text(Format.kilometers(volume.stats.distance))
        .font(.system(.title, design: .serif, weight: .medium))
      Text("全年已记录 \(volume.stats.count) 次行驶 · " + Format.money(volume.stats.cost))
        .font(.footnote)
    }
    .foregroundStyle(Color.white)
    .padding(21).frame(maxWidth: .infinity, minHeight: 192, alignment: .leading)
    .background {
      Image(volume.scene.rawValue).resizable().scaledToFill()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(LinearGradient(colors: [.black.opacity(0.76), .clear], startPoint: .leading, endPoint: .trailing))
    }
    .clipShape(RoundedRectangle(cornerRadius: 21))
    .multilineTextAlignment(.leading)
  }

  private func chapterHeader(_ key: String, _ monthly: TravelReceipt?) -> some View {
    HStack {
      Button {
        if !folded.insert(key).inserted { folded.remove(key) }
      } label: {
        Label(monthLabel(key), systemImage: folded.contains(key) ? "chevron.right" : "chevron.down")
          .font(.system(.headline, design: .serif)).backgroundText()
      }.buttonStyle(.plain)
      Spacer()
      if let monthly {
        Button("月票", systemImage: "ticket") { receipt = monthly }.buttonStyle(.glass)
      }
    }.padding(.top, 4)
  }

  @ViewBuilder
  private func tripMenu(_ trip: TripRecord) -> some View {
    Button("编辑行程", systemImage: "pencil") { tripBeingEdited = trip }
    Button("修改时间", systemImage: "clock") { beginDateEdit(trip: trip) }
    Button("删除行程", systemImage: "trash", role: .destructive) { requestDeleteTrip(trip) }
  }

  private func driveStub(_ ticket: TravelReceipt, fills: [FuelRecord], warning: String?) -> some View {
    let trip = ticket.last
    return Button { receipt = ticket } label: {
      HStack(spacing: 12) {
        Image(ticket.scene.rawValue).resizable().scaledToFill()
          .frame(width: 62, height: 86, alignment: .bottom).clipped()
        VStack(alignment: .leading, spacing: 6) {
          Text(Format.dateTime(isoString: trip.date)).font(.caption.monospacedDigit())
          Text(Format.kilometers(trip.distance) + " · " + Format.money(trip.cost))
            .font(.system(.headline, design: .serif))
          Text(trip.note.isEmpty ? ticket.caption + "   № " + ticket.serial : trip.note)
            .font(.footnote).lineLimit(2)
          ForEach(fills) { fill in
            Label(Format.fuel(fill.fuelAdded) + " · " + Format.money(fill.totalCost), systemImage: "fuelpump")
              .font(.caption)
          }
          if let warning { Text(warning).font(.caption.bold()) }
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.caption)
      }
      .padding(12).multilineTextAlignment(.leading)
      .foregroundStyle(Color.journalInk)
      .background(Color(red: 1, green: 0.976, blue: 0.90))
      .clipShape(TornPaper())
      .shadow(color: .black.opacity(0.09), radius: 3, y: 3)
    }.buttonStyle(PressableButtonStyle())
      .contextMenu { tripMenu(trip) }
  }

  private func fuelStub(_ fill: FuelRecord, warning: String?) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Label(Format.dateTime(isoString: fill.date) + " · " + (fill.station.isEmpty ? "加油" : fill.station),
            systemImage: "fuelpump").font(.footnote)
      Text(Format.fuel(fill.fuelAdded) + " × " + Format.fuelPrice(fill.pricePerLiter) + "   " + Format.money(fill.totalCost))
        .font(.system(.body, design: .serif))
      if let warning { Text(warning).font(.caption.bold()) }
    }.padding(.leading, 15).padding(.vertical, 8)
      .frame(maxWidth: .infinity, alignment: .leading)
      .overlay(alignment: .leading) { Capsule().fill(Color.orange).frame(width: 3) }
      .backgroundText()
      .contextMenu {
        if fill.relatedTripID == nil {
          Button("编辑加油") { fuelBeingEdited = fill }
          Button("修改时间") { beginDateEdit(record: fill) }
          Button("删除加油", role: .destructive) { requestDeleteFuel(fill) }
        }
      }
  }

  private var filterBar: some View {
    HStack(spacing: 10) {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass")
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
        TextField(
          segment == .trips ? "搜索备注或日期" : "搜索加油站、备注或日期",
          text: $searchText
        )
        .textFieldStyle(.plain)
        .autocorrectionDisabled()
        if !searchText.isEmpty {
          Button {
            searchText = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
              .foregroundStyle(.secondary)
          }
          .accessibilityLabel("清除搜索")
        }
      }
      .padding(.horizontal, 12)
      .frame(height: 40)
      .background(
        .thinMaterial,
        in: RoundedRectangle(cornerRadius: 12, style: .continuous))

      Menu {
        Button("全部月份") { selectedMonth = nil }
        ForEach(availableMonths, id: \.self) { month in
          Button(monthLabel(month)) { selectedMonth = month }
        }
      } label: {
        HStack(spacing: 4) {
          Text(selectedMonth.map(monthLabel) ?? "全部月份")
            .lineLimit(1)
          Image(systemName: "chevron.up.chevron.down")
            .font(.caption2)
        }
        .font(.subheadline)
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(
          .thinMaterial,
          in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      }
      .accessibilityLabel(
        "月份筛选，当前\(selectedMonth.map(monthLabel) ?? "全部月份")")
    }
  }

  private var noResultsView: some View {
    Group {
      VStack(spacing: 12) {
        EmptyStateView(
          systemImage: "magnifyingglass",
          title: "没有符合条件的记录",
          message: "换个关键词或月份试试。")
        Button("清除筛选") {
          searchText = ""
          selectedMonth = nil
        }
        .buttonStyle(.glass)
      }
      .padding(16)
    }
  }

  // MARK: Trips

  @ViewBuilder
  private var tripList: some View {
    let trips = filteredTrips
    if allTrips.isEmpty {
      ScrollView {
        journalHeader.padding(.horizontal)
        EmptyStateView(
          systemImage: "gauge", title: "暂无行程记录",
          message: "在“记录”页保存行程后会出现在这里。"
        )
        .padding(16)
      }
    } else if trips.isEmpty {
      ScrollView { journalHeader.padding(.horizontal); noResultsView }
    } else {
      let anomalies = Statistics.consumptionAnomalyTexts(
        trips: Statistics.visibleTrips(data))
      List {
        journalHeader
          .listRowBackground(Color.clear)
          .listRowSeparator(.hidden)
          .buttonStyle(.borderless)
        ForEach(
          Statistics.groupHistory(trips, date: \.date)
        ) { group in
          Section {
            ForEach(group.records) { trip in
              tripRow(trip, anomaly: anomalies[trip.id])
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .swipeActions(edge: .leading) {
                  Button {
                    beginDateEdit(trip: trip)
                  } label: {
                    Label("改时间", systemImage: "clock")
                  }
                  .tint(.indigo)
                  Button {
                    tripBeingEdited = trip
                  } label: {
                    Label("编辑", systemImage: "pencil")
                  }
                  .tint(.blue)
                }
                .swipeActions(edge: .trailing) {
                  Button(role: .destructive) {
                    requestDeleteTrip(trip)
                  } label: {
                    Label("删除", systemImage: "trash")
                  }
                }
            }
          } header: {
            Text(group.title)
              .backgroundText()
          }
        }
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
    }
  }

  private func isBaseline(_ trip: TripRecord) -> Bool {
    Statistics.isInitialSnapshotTrip(
      settings: data.settings, trip: trip)
  }

  @ViewBuilder
  private func tripRow(_ trip: TripRecord, anomaly: String?) -> some View {
    if isBaseline(trip), let snapshot = data.settings.initialSnapshot {
      baselineRow(trip, snapshot: snapshot)
    } else {
      drivingTripRow(trip, anomaly: anomaly)
    }
  }

  private func baselineRow(
    _ trip: TripRecord, snapshot: InitialVehicleSnapshot
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: "flag.checkered")
          .font(.body)
          .frame(width: 42, height: 42)
          .background(.thinMaterial, in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 8) {
            Text(Format.dateOnly(isoString: trip.date))
              .font(.headline)
              .lineLimit(1)
            StatusPill(label: "初始基线")
          }
          Text(Format.timeOnly(isoString: trip.date))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        Spacer()
        Button {
          tripBeingEdited = trip
        } label: {
          Image(systemName: "pencil")
            .frame(width: 36, height: 36)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel("编辑初始基线")
        Button {
          beginDateEdit(trip: trip)
        } label: {
          Image(systemName: "clock")
            .frame(width: 36, height: 36)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel("修改初始基线时间")
      }

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 130), spacing: 8)],
        alignment: .leading, spacing: 6
      ) {
        summaryText("总里程 \(Format.kilometers(snapshot.odometer))")
        summaryText(
          "历史油费 \(Format.money(snapshot.historicalFuelTotalCost))")
        summaryText("剩余油量 \(Format.fuel(snapshot.fuelRemaining))")
      }

      Text("初始里程与历史油费只计入报表「全部」，不计入本月/上月/一年。左滑可编辑数值或修改时间，时间可一直往前调。")
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
    .padding(16)
    .cardSurface()
    .accessibilityElement(children: .contain)
  }

  private func drivingTripRow(
    _ trip: TripRecord, anomaly: String?
  ) -> some View {
    let isLatest = trip.id == latestTrip?.id
    let isExpanded = expandedIDs.contains(trip.id)
    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: "gauge")
          .font(.body)
          .frame(width: 42, height: 42)
          .background(.thinMaterial, in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 8) {
            Text(Format.dateOnly(isoString: trip.date))
              .font(.headline)
              .lineLimit(1)
            if isLatest {
              StatusPill(label: "最新")
            }
          }
          Text(Format.timeOnly(isoString: trip.date))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        Spacer()
        Button {
          tripBeingEdited = trip
        } label: {
          Image(systemName: "pencil")
            .frame(width: 36, height: 36)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel("编辑行程")
      }

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 130), spacing: 8)],
        alignment: .leading, spacing: 6
      ) {
        summaryText("行驶 \(Format.kilometers(trip.distance))")
        summaryText(
          "油耗 \(Format.fuelConsumption(trip.fuelConsumption))")
        summaryText("花费 \(Format.money(trip.cost))")
      }

      if let anomaly {
        StatusPill(label: anomaly, tint: .orange)
      }

      if isExpanded {
        VStack(alignment: .leading, spacing: 6) {
          StatRow(title: "耗油", value: Format.fuel(trip.fuelUsed))
          StatRow(
            title: "计费均价",
            value: Format.fuelPrice(trip.pricePerLiterUsed))
          StatRow(
            title: "总里程",
            value: Format.kilometers(trip.odometer))
          StatRow(
            title: "剩余油量",
            value: Format.fuel(trip.fuelRemaining))
          if !trip.note.isEmpty {
            Text(trip.note)
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
      }

      HStack {
        expandButton(isExpanded: isExpanded, id: trip.id)
        if trip.distance > 0 {
          Spacer()
          Button {
            receipt = TicketBook(data: data, includePeriods: false).trips.first { $0.id == trip.id }
          } label: {
            Label("小票", systemImage: "doc.text").fixedSize()
          }
          .buttonStyle(.glass)
        }
      }
    }
    .padding(16)
    .cardSurface()
    .accessibilityElement(children: .contain)
  }

  // MARK: Fuel

  @ViewBuilder
  private var fuelList: some View {
    let records = filteredFuel
    if sortedFuel.isEmpty {
      ScrollView {
        journalHeader.padding(.horizontal)
        EmptyStateView(
          systemImage: "fuelpump", title: "暂无加油记录",
          message: "记录行程时勾选“本次加过油”，或点右上角单独新增。"
        )
        .padding(16)
      }
    } else if records.isEmpty {
      ScrollView { journalHeader.padding(.horizontal); noResultsView }
    } else {
      // Anomaly hints always use the full record set, not the
      // filtered subset.
      let anomalies = Statistics.fuelPriceAnomalyTexts(
        records: sortedFuel)
      List {
        journalHeader
          .listRowBackground(Color.clear)
          .listRowSeparator(.hidden)
          .buttonStyle(.borderless)
        ForEach(
          Statistics.groupHistory(records, date: \.date)
        ) { group in
          Section {
            ForEach(group.records) { record in
              fuelRow(record, anomaly: anomalies[record.id])
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .swipeActions(edge: .leading) {
                  Button {
                    beginDateEdit(record: record)
                  } label: {
                    Label("改时间", systemImage: "clock")
                  }
                  .tint(.indigo)
                  if record.relatedTripID == nil {
                    Button {
                      fuelBeingEdited = record
                    } label: {
                      Label("编辑", systemImage: "pencil")
                    }
                    .tint(.blue)
                  }
                }
                .swipeActions(edge: .trailing) {
                  if record.relatedTripID == nil {
                    Button(role: .destructive) {
                      requestDeleteFuel(record)
                    } label: {
                      Label("删除", systemImage: "trash")
                    }
                  }
                }
            }
          } header: {
            Text(group.title)
              .backgroundText()
          }
        }
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
    }
  }

  private func fuelRow(_ record: FuelRecord, anomaly: String?) -> some View {
    let isLatest = record.id == latestFuel?.id
    let isExpanded = expandedIDs.contains(record.id)
    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: "fuelpump")
          .font(.body)
          .frame(width: 42, height: 42)
          .background(.thinMaterial, in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 8) {
            Text(Format.dateOnly(isoString: record.date))
              .font(.headline)
              .lineLimit(1)
            if isLatest {
              StatusPill(label: "最新")
            }
          }
          Text(Format.timeOnly(isoString: record.date))
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        Spacer()
        if record.relatedTripID == nil {
          Button {
            fuelBeingEdited = record
          } label: {
            Image(systemName: "pencil")
              .frame(width: 36, height: 36)
          }
          .buttonStyle(PressableButtonStyle())
          .accessibilityLabel("编辑加油记录")
        }
      }

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 130), spacing: 8)],
        alignment: .leading, spacing: 6
      ) {
        summaryText("加油 \(Format.fuel(record.fuelAdded))")
        summaryText("总金额 \(Format.money(record.totalCost))")
        summaryText("油价 \(Format.fuelPrice(record.pricePerLiter))")
      }

      if let anomaly {
        StatusPill(label: anomaly, tint: .orange)
      }

      if isExpanded {
        VStack(alignment: .leading, spacing: 6) {
          StatRow(
            title: "总里程",
            value: Format.kilometers(record.odometer))
          StatRow(
            title: "加油后剩余",
            value: Format.fuel(record.fuelRemainingAfter))
          if !record.station.isEmpty {
            Text(record.station)
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
          if record.relatedTripID != nil {
            Text("随行程估算加油")
              .font(.subheadline)
              .foregroundStyle(.secondary)
          } else if !record.note.isEmpty {
            Text(record.note)
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
      }

      expandButton(isExpanded: isExpanded, id: record.id)
    }
    .padding(16)
    .cardSurface()
    .accessibilityElement(children: .contain)
  }

  private func summaryText(_ text: String) -> some View {
    Text(text)
      .font(.subheadline.monospacedDigit())
      .foregroundStyle(.secondary)
      .lineLimit(1)
      .minimumScaleFactor(0.8)
  }

  private func expandButton(isExpanded: Bool, id: String) -> some View {
    Button {
      withAnimation(Design.spring(reduceMotion: reduceMotion)) {
        if isExpanded {
          expandedIDs.remove(id)
        } else {
          expandedIDs.insert(id)
        }
      }
    } label: {
      HStack(spacing: 4) {
        Text(isExpanded ? "收起详情" : "展开详情")
        Image(systemName: "chevron.down")
          .rotationEffect(.degrees(isExpanded ? 180 : 0))
      }
      .font(.caption.weight(.medium))
      .foregroundStyle(.secondary)
      .frame(minHeight: 32)
    }
    .buttonStyle(PressableButtonStyle())
    .accessibilityLabel(isExpanded ? "收起详情" : "展开详情")
  }

  // MARK: Actions

  private func beginDateEdit(trip: TripRecord) {
    guard
      let bounds = StoreOperations.tripDateEditBounds(
        data: data, tripID: trip.id),
      let current = ISODate.parse(trip.date)
    else { return }
    dateEditTarget = DateEditTarget(
      id: trip.id, kind: .trip,
      title: isBaseline(trip) ? "修改初始基线时间" : "修改行程时间",
      currentDate: current, bounds: bounds)
  }

  private func beginDateEdit(record: FuelRecord) {
    guard
      let bounds = StoreOperations.fuelDateEditBounds(
        data: data, recordID: record.id),
      let current = ISODate.parse(record.date)
    else { return }
    dateEditTarget = DateEditTarget(
      id: record.id, kind: .fuel, title: "修改加油时间",
      currentDate: current, bounds: bounds)
  }

  private func requestDeleteTrip(_ trip: TripRecord) {
    if isBaseline(trip), data.trips.count > 1 {
      journal.showNotice(StoreOperations.baselineDeleteMessage)
      return
    }
    tripPendingDelete = trip
  }

  private func requestDeleteFuel(_ record: FuelRecord) {
    guard record.relatedTripID == nil else {
      journal.showNotice(StoreOperations.linkedFuelMessage)
      return
    }
    fuelPendingDelete = record
  }

  private func deleteTrip(_ trip: TripRecord) {
    do {
      let next = try StoreOperations.deleteTrip(
        data: data, tripID: trip.id)
      journal.commitData(next, message: "行程记录已删除。")
    } catch let error as JournalError {
      journal.showNotice(error.message)
    } catch {
      journal.showNotice("删除失败，请重试。")
    }
  }

  private func deleteFuel(_ record: FuelRecord) {
    do {
      let next = try StoreOperations.deleteFuelRecord(
        data: data, recordID: record.id)
      journal.commitData(next, message: "加油记录已删除。")
    } catch let error as JournalError {
      journal.showNotice(error.message)
    } catch {
      journal.showNotice("删除失败，请重试。")
    }
  }
}

// MARK: - Standalone fuel record editor

struct FuelRecordEditor: View {
  @Environment(JournalStore.self) private var journal
  @Environment(\.dismiss) private var dismiss

  var editingRecord: FuelRecord?

  @State private var date: Date
  @State private var odometerText: String
  @State private var fuelAddedText: String
  @State private var totalCostText: String
  @State private var remainingAfterText: String
  @State private var stationText: String
  @State private var noteText: String
  @State private var errorMessage: String?
  @State private var errorCount = 0
  @FocusState private var focusedField: String?

  init(editingRecord: FuelRecord? = nil) {
    self.editingRecord = editingRecord
    _date = State(
      initialValue: editingRecord.flatMap { ISODate.parse($0.date) }
        ?? Date())
    _odometerText = State(
      initialValue: editingRecord.map {
        Format.editableNumber($0.odometer)
      } ?? "")
    _fuelAddedText = State(
      initialValue: editingRecord.map {
        Format.editableNumber($0.fuelAdded)
      } ?? "")
    _totalCostText = State(
      initialValue: editingRecord.map {
        Format.editableNumber($0.totalCost)
      } ?? "")
    _remainingAfterText = State(
      initialValue: editingRecord.map {
        Format.editableNumber($0.fuelRemainingAfter)
      } ?? "")
    _stationText = State(initialValue: editingRecord?.station ?? "")
    _noteText = State(initialValue: editingRecord?.note ?? "")
  }

  private var input: StoreOperations.FuelInput {
    StoreOperations.FuelInput(
      date: date,
      odometer: Format.parseNumber(odometerText),
      fuelAdded: Format.parseNumber(fuelAddedText),
      totalCost: Format.parseNumber(totalCostText),
      fuelRemainingAfter: Format.parseNumber(remainingAfterText),
      station: stationText.trimmingCharacters(
        in: .whitespacesAndNewlines),
      note: noteText.trimmingCharacters(in: .whitespacesAndNewlines)
    )
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: Design.cardSpacing) {
          VStack(alignment: .leading, spacing: 16) {
            SectionTitle(
              title: editingRecord == nil
                ? "新增加油" : "编辑加油",
              systemImage: "fuelpump")
            DatePicker(
              "记录时间", selection: $date,
              in: dateRange,
              displayedComponents: [.date, .hourAndMinute]
            )
            .font(.subheadline.weight(.medium))
            JournalField(
              label: "加油时总里程", text: $odometerText,
              placeholder: latestTripOdometerPlaceholder,
              suffix: "km"
            )
            .focused($focusedField, equals: "odometer")
            JournalField(
              label: "加油升数", text: $fuelAddedText,
              placeholder: "例如 20", suffix: "L"
            )
            .focused($focusedField, equals: "added")
            JournalField(
              label: "加油总价", text: $totalCostText,
              placeholder: "例如 180", suffix: "¥"
            )
            .focused($focusedField, equals: "cost")
            if let added = Format.parseNumber(fuelAddedText),
              added > 0,
              let cost = Format.parseNumber(totalCostText)
            {
              StatRow(
                title: "自动计算油价",
                value: Format.fuelPrice(cost / added))
            }
            JournalField(
              label: "加油后剩余油量",
              text: $remainingAfterText,
              placeholder: suggestedRemainingPlaceholder,
              suffix: "L"
            )
            .focused($focusedField, equals: "remaining")
            JournalField(
              label: "加油站（可选）", text: $stationText,
              placeholder: "例如 中石化", keyboard: .default
            )
            .focused($focusedField, equals: "station")
            JournalField(
              label: "备注（可选）", text: $noteText,
              placeholder: "", keyboard: .default
            )
            .focused($focusedField, equals: "note")
          }
          .padding(20)
          .cardSurface()

          if let errorMessage {
            WarningBanner(message: errorMessage, isError: true)
          }

          Button {
            save()
          } label: {
            Label(
              editingRecord == nil ? "保存" : "保存修改",
              systemImage: "checkmark.circle.fill"
            )
            .font(.headline)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
          }
          .buttonStyle(.glassProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
      }
      .journalBackground()
      .navigationTitle(editingRecord == nil ? "新增加油" : "编辑加油")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("取消") { dismiss() }
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("完成") { focusedField = nil }
        }
      }
      .sensoryFeedback(.error, trigger: errorCount)
    }
  }

  private var dateRange: ClosedRange<Date> {
    if let editingRecord,
      let bounds = StoreOperations.fuelDateEditBounds(
        data: journal.data, recordID: editingRecord.id)
    {
      let lower = bounds.lower ?? .distantPast
      let upper = bounds.upper ?? .distantFuture
      return lower...max(lower, upper)
    }
    return Date.distantPast...Date.distantFuture
  }

  private var latestTripOdometerPlaceholder: String {
    FuelCalculation.latestTrip(journal.data.trips).map {
      "上次 \(Format.kilometers($0.odometer))"
    } ?? "例如 13642"
  }

  private var suggestedRemainingPlaceholder: String {
    let latest = FuelCalculation.latestTrip(journal.data.trips)
    let added = Format.parseNumber(fuelAddedText) ?? 0
    guard let latest else { return "例如 45" }
    let suggested = min(
      latest.fuelRemaining + added,
      journal.data.settings.tankCapacity)
    return "约 \(Format.fuel(suggested))"
  }

  private func save() {
    focusedField = nil
    if let problem = StoreOperations.validateFuelInput(
      data: journal.data, input: input,
      editingRecordID: editingRecord?.id)
    {
      errorMessage = problem
      errorCount += 1
      return
    }
    do {
      let next = try StoreOperations.saveFuelRecord(
        data: journal.data, input: input,
        editingRecordID: editingRecord?.id)
      journal.commitData(
        next,
        message: editingRecord == nil
          ? "加油记录已保存。" : "加油记录已更新。")
      dismiss()
    } catch let error as JournalError {
      errorMessage = error.message
      errorCount += 1
    } catch {
      errorMessage = "暂时无法保存，请检查输入。"
      errorCount += 1
    }
  }
}

// MARK: - Date editing

struct DateEditTarget: Identifiable {
  enum Kind {
    case trip
    case fuel
  }

  var id: String
  var kind: Kind
  var title: String
  var currentDate: Date
  var bounds: StoreOperations.DateEditBounds
}

/// Edit only a record's time, constrained between its neighbours on
/// the timeline so record order never changes.
struct DateEditSheet: View {
  @Environment(JournalStore.self) private var journal
  @Environment(\.dismiss) private var dismiss

  var target: DateEditTarget
  @State private var date: Date
  @State private var errorMessage: String?

  init(target: DateEditTarget) {
    self.target = target
    // Legacy data can sit outside its bounds (e.g. an initial
    // baseline typed in after the first trip); start clamped inside.
    var initial = target.currentDate
    if let upper = target.bounds.upper, initial > upper {
      initial = upper
    }
    if let lower = target.bounds.lower, initial < lower {
      initial = lower
    }
    _date = State(initialValue: initial)
  }

  private var range: ClosedRange<Date> {
    let lower = target.bounds.lower ?? .distantPast
    let upper = target.bounds.upper ?? .distantFuture
    return lower...max(lower, upper)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          DatePicker(
            "记录时间", selection: $date, in: range,
            displayedComponents: [.date, .hourAndMinute])
        } footer: {
          Text(boundsDescription)
        }
        if let errorMessage {
          Section {
            Text(errorMessage)
              .foregroundStyle(.red)
          }
        }
      }
      .navigationTitle(target.title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("取消") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("保存") { save() }
        }
      }
    }
    .presentationDetents([.medium])
  }

  private var boundsDescription: String {
    if let upper = target.bounds.upper, target.currentDate > upper {
      return
        "这条记录当前的时间晚于下一条记录（\(Format.dateTime(isoString: ISODate.string(from: upper)))），保存前请往前调整。可一直往前调。"
    }
    return switch (target.bounds.lower, target.bounds.upper) {
    case (nil, nil):
      "这是唯一一条记录，时间可任意调整。"
    case (nil, let upper?):
      "可一直往前调，但不能晚于下一条记录（\(Format.dateTime(isoString: ISODate.string(from: upper)))）。"
    case (let lower?, nil):
      "不能早于上一条记录（\(Format.dateTime(isoString: ISODate.string(from: lower)))）。"
    case (let lower?, let upper?):
      "只能在上一条（\(Format.dateTime(isoString: ISODate.string(from: lower))))与下一条（\(Format.dateTime(isoString: ISODate.string(from: upper))))之间调整，记录顺序不会改变。"
    }
  }

  private func save() {
    do {
      let next: WayJournalData
      switch target.kind {
      case .trip:
        next = try StoreOperations.updateTripDate(
          data: journal.data, tripID: target.id, newDate: date)
      case .fuel:
        next = try StoreOperations.updateFuelRecordDate(
          data: journal.data, recordID: target.id, newDate: date)
      }
      journal.commitData(next, message: "记录时间已更新。")
      dismiss()
    } catch let error as JournalError {
      errorMessage = error.message
    } catch {
      errorMessage = "暂时无法保存，请重试。"
    }
  }
}
