import SwiftUI

/// Trip entry form: initial-state record, normal trip, and editing
/// any existing trip (later records recalculate on save). Entry
/// modes, conversions, warnings, and validation mirror the web
/// RecordView.
struct RecordView: View {
  @Environment(\.journalBottomClearance) private var barClearance
  @Environment(JournalStore.self) private var journal
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var editingTrip: TripRecord?
  var onFinish: (() -> Void)?

  private enum FuelEntryMode: String, CaseIterable {
    case remaining
    case consumption

    var label: String {
      switch self {
      case .remaining: "剩余油量"
      case .consumption: "此次油耗"
      }
    }
  }

  @State private var date: Date
  @State private var odometerText: String
  @State private var fuelRemainingText: String
  @State private var consumptionText: String
  @State private var entryMode: FuelEntryMode = .remaining
  @State private var preference: FuelInputPreference
  @State private var refueled: Bool
  @State private var fuelAddedText: String
  @State private var fuelTotalCostText: String
  @State private var stationText: String
  @State private var noteText: String
  @State private var historicalCostText: String
  @State private var initialPriceText: String
  @State private var errorMessage: String?
  @State private var receipt: TravelReceipt?
  @AppStorage("printTickets") private var autoPrint = true
  @State private var saveCount = 0
  @State private var errorCount = 0
  @FocusState private var focusedField: String?

  init(editingTrip: TripRecord? = nil, onFinish: (() -> Void)? = nil) {
    self.editingTrip = editingTrip
    self.onFinish = onFinish
    _date = State(
      initialValue: editingTrip.flatMap { ISODate.parse($0.date) }
        ?? Date())
    _odometerText = State(
      initialValue: editingTrip.map {
        Format.editableNumber($0.odometer)
      } ?? "")
    _fuelRemainingText = State(initialValue: "")
    _consumptionText = State(initialValue: "")
    _preference = State(initialValue: .liters)
    _refueled = State(initialValue: false)
    _fuelAddedText = State(initialValue: "")
    _fuelTotalCostText = State(initialValue: "")
    _stationText = State(initialValue: "")
    _noteText = State(initialValue: editingTrip?.note ?? "")
    _historicalCostText = State(initialValue: "")
    _initialPriceText = State(initialValue: "")
  }

  private var data: WayJournalData { journal.data }

  /// Trips before the edited one on the timeline; for a new trip,
  /// all existing trips. Preview and validation run against these.
  private var baseTrips: [TripRecord] {
    guard let editingTrip else { return data.trips }
    let ordered = Recalculation.timelineTrips(data)
    guard
      let index = ordered.firstIndex(where: {
        $0.id == editingTrip.id
      })
    else {
      return data.trips.filter { $0.id != editingTrip.id }
    }
    return Array(ordered[..<index])
  }

  private var latestTrip: TripRecord? {
    editingTrip == nil
      ? FuelCalculation.latestTrip(baseTrips) : baseTrips.last
  }

  private var isEditingBaseline: Bool {
    editingTrip.map {
      Statistics.isInitialSnapshotTrip(
        settings: data.settings, trip: $0)
    } ?? false
  }

  private var isInitialRecord: Bool {
    isEditingBaseline || (editingTrip == nil && latestTrip == nil)
  }

  private var dateRange: ClosedRange<Date> {
    if let editingTrip,
      let bounds = StoreOperations.tripDateEditBounds(
        data: data, tripID: editingTrip.id)
    {
      let lower = bounds.lower ?? .distantPast
      let upper = bounds.upper ?? .distantFuture
      return lower...max(lower, upper)
    }
    let lower =
      latestTrip.flatMap { ISODate.parse($0.date) } ?? .distantPast
    return lower...Date.distantFuture
  }

  private var parsedOdometer: Double? {
    Format.parseNumber(odometerText)
  }

  private var parsedFuelInput: Double? {
    Format.parseNumber(fuelRemainingText)
  }

  private var directFuelRemaining: Double? {
    guard let parsedFuelInput else { return nil }
    return preference == .liters
      ? parsedFuelInput
      : data.settings.tankCapacity * parsedFuelInput / 100
  }

  private var input: StoreOperations.TripInput {
    StoreOperations.TripInput(
      date: date,
      odometer: parsedOdometer,
      fuelRemaining: entryMode == .remaining
        ? directFuelRemaining : nil,
      tripConsumption: entryMode == .consumption
        ? Format.parseNumber(consumptionText) : nil,
      fuelPreference: preference,
      refueledDuringTrip: refueled,
      refuelAdded: Format.parseNumber(fuelAddedText),
      refuelTotalCost: Format.parseNumber(fuelTotalCostText),
      refuelStation: stationText.trimmingCharacters(
        in: .whitespacesAndNewlines),
      historicalFuelTotalCost: Format.parseNumber(historicalCostText),
      initialTankAveragePrice: Format.parseNumber(initialPriceText),
      note: noteText.trimmingCharacters(in: .whitespacesAndNewlines)
    )
  }

  private var resolvedFuelRemaining: Double? {
    StoreOperations.resolvedFuelRemaining(
      data: data, input: input, excludingTripID: editingTrip?.id)
  }

  private var preview: TripCalculationResult? {
    StoreOperations.previewTrip(
      data: data, input: input, excludingTripID: editingTrip?.id)
  }

  private var validationError: String? {
    StoreOperations.validateTripInput(
      data: data, input: input, excludingTripID: editingTrip?.id)
  }

  private var distancePreview: Double? {
    guard let latestTrip, let parsedOdometer else { return nil }
    return parsedOdometer - latestTrip.odometer
  }

  private var highConsumptionWarning: String? {
    guard let preview else { return nil }
    let recent = Statistics.tripStats(
      Array(
        Statistics.sortedTripsDescending(
          baseTrips.filter { $0.distance > 0 }
        ).prefix(5)))
    guard recent.averageConsumption > 0,
      preview.fuelConsumption > recent.averageConsumption * 1.25
    else { return nil }
    let delta = Format.deltaPercentText(
      preview.fuelConsumption / recent.averageConsumption - 1)
    return "本次油耗比近 \(recent.count) 次平均高 \(delta)，请确认输入是否准确。"
  }

  private var immediateError: String? {
    if let distancePreview, distancePreview < 0 {
      return FuelCalculationError.odometerLessThanPrevious.message
    }
    if let resolvedFuelRemaining,
      resolvedFuelRemaining < 0
        || resolvedFuelRemaining > data.settings.tankCapacity
    {
      return FuelCalculationError.fuelRemainingOutOfRange.message
    }
    return nil
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: Design.cardSpacing) {
          JournalCover(scene: .entry(at: date), title: data.settings.carName,
                       chapter: isInitialRecord ? "建档" : "行程记录",
                       detail: latestTrip.map { "上次里程  " + Format.kilometers($0.odometer) } ?? "从这里开始记录")

          stateSection
          if !isInitialRecord {
            refuelSection
          }
          if let preview, !isInitialRecord {
            previewCard(preview)
              .transition(
                .opacity.combined(
                  with: .move(edge: .bottom)))
          }
          if let immediateError {
            WarningBanner(message: immediateError, isError: true)
          } else if let highConsumptionWarning {
            WarningBanner(
              message: highConsumptionWarning, isError: false)
          }
          if let errorMessage {
            WarningBanner(message: errorMessage, isError: true)
          }
          saveButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .animation(
          Design.spring(reduceMotion: reduceMotion),
          value: preview != nil
        )
        .animation(
          Design.spring(reduceMotion: reduceMotion), value: refueled)
      }
      .scrollDismissesKeyboard(.interactively)
      .safeAreaPadding(.bottom, editingTrip == nil ? barClearance : 0)
      .journalBackground()
      .navigationBarTitleDisplayMode(.inline)
      .navigationTitle(
        isEditingBaseline
          ? "编辑初始基线"
          : editingTrip != nil
            ? "编辑行程"
            : isInitialRecord ? "初始数据" : "新增行程"
      )
      .toolbar {
        if editingTrip != nil {
          ToolbarItem(placement: .cancellationAction) {
            Button("取消") { dismiss() }
          }
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("完成") { focusedField = nil }
        }
      }
      .onAppear(perform: prepareInitialState)
      .fullScreenCover(item: $receipt) { ticket in
        ReceiptView(ticket: ticket, printing: true)
      }
      .sensoryFeedback(.success, trigger: saveCount)
      .sensoryFeedback(.error, trigger: errorCount)
    }
  }

  private func prepareInitialState() {
    preference = data.settings.fuelInputPreference
    // Legacy baseline dates can sit outside their bounds; clamp so
    // the picker starts from a saveable value.
    if editingTrip != nil {
      date = min(max(date, dateRange.lowerBound), dateRange.upperBound)
    }
    if let editingTrip {
      fuelRemainingText = Format.editableNumber(
        preference == .liters
          ? editingTrip.fuelRemaining
          : data.settings.tankCapacity == 0
            ? 0
            : editingTrip.fuelRemaining
              / data.settings.tankCapacity * 100)
      if let fuel = data.fuelRecords.first(where: {
        $0.relatedTripID == editingTrip.id
      }) {
        refueled = true
        fuelAddedText = Format.editableNumber(fuel.fuelAdded)
        fuelTotalCostText = Format.editableNumber(fuel.totalCost)
        stationText = fuel.station
      }
      if isEditingBaseline, let snapshot = data.settings.initialSnapshot {
        historicalCostText = Format.editableNumber(
          snapshot.historicalFuelTotalCost)
        initialPriceText = Format.editableNumber(
          snapshot.historicalFuelPrice)
      }
    }
  }

  // MARK: Sections

  private var preferenceBinding: Binding<FuelInputPreference> {
    Binding(
      get: { preference },
      set: { next in
        if entryMode == .remaining, let directFuelRemaining {
          fuelRemainingText = Format.editableNumber(
            next == .liters
              ? directFuelRemaining
              : data.settings.tankCapacity == 0
                ? 0
                : directFuelRemaining
                  / data.settings.tankCapacity * 100)
        }
        preference = next
      })
  }

  private var stateSection: some View {
    VStack(alignment: .leading, spacing: 16) {
      SectionTitle(
        title: isInitialRecord ? "初始状态" : "车辆状态",
        systemImage: "gauge")

      DatePicker(
        "记录时间", selection: $date,
        in: dateRange,
        displayedComponents: [.date, .hourAndMinute]
      )
      .font(.subheadline.weight(.medium))

      JournalField(
        label: "当前总里程",
        text: $odometerText,
        placeholder: latestTrip.map {
          "上次 \(Format.kilometers($0.odometer))"
        } ?? "例如 13642",
        suffix: "km",
        meta: distancePreview.map {
          "本段 \(Format.kilometers($0))"
        }
      )
      .focused($focusedField, equals: "odometer")

      if !isInitialRecord {
        Picker("录入方式", selection: entryModeBinding) {
          ForEach(FuelEntryMode.allCases, id: \.self) { mode in
            Text(mode.label).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        .accessibilityLabel("剩余油量或此次油耗录入")
      }

      if entryMode == .consumption {
        JournalField(
          label: "此次油耗",
          text: $consumptionText,
          placeholder: "例如 6.5",
          suffix: "L/100km",
          meta: resolvedFuelRemaining.map {
            "折算剩余 \(Format.fuel($0))"
          }
        )
        .focused($focusedField, equals: "consumption")
      } else {
        HStack {
          Text("油量单位").font(.subheadline)
          Spacer()
          Picker("油量单位", selection: preferenceBinding) {
            ForEach(FuelInputPreference.allCases, id: \.self) { option in
              Text(option.title).tag(option)
            }
          }.pickerStyle(.menu)
        }
        JournalField(
          label: preference.fieldTitle,
          text: $fuelRemainingText,
          placeholder: fuelPlaceholder,
          suffix: preference.unitHint,
          meta: previousFuelText.map { "上次 \($0)" }
        )
        .focused($focusedField, equals: "fuel")
      }

      if let hint = fuelInputHint {
        Text(hint)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .contentTransition(.numericText())
      }

      if isInitialRecord {
        JournalField(
          label: "以前加油总花费",
          text: $historicalCostText,
          placeholder: "例如 7259",
          suffix: "¥"
        )
        .focused($focusedField, equals: "historical")
        JournalField(
          label: "以前油价估算",
          text: $initialPriceText,
          placeholder: "例如 8",
          suffix: "¥/L"
        )
        .focused($focusedField, equals: "initialPrice")
        if let historical = Format.parseNumber(historicalCostText),
          let price = Format.parseNumber(initialPriceText),
          price > 0
        {
          VStack(spacing: 8) {
            StatRow(
              title: "历史估算加油",
              value: Format.fuel(historical / price))
            StatRow(
              title: "历史估算已耗",
              value: Format.fuel(
                max(
                  historical / price
                    - (resolvedFuelRemaining ?? 0), 0)))
          }
          .padding(14)
          .background(
            .thinMaterial,
            in: RoundedRectangle(
              cornerRadius: 16, style: .continuous))
        }
      }

      JournalField(
        label: "备注（可选）",
        text: $noteText,
        placeholder: "例如 高速为主",
        keyboard: .default
      )
      .focused($focusedField, equals: "note")
    }
    .page()
  }

  private var entryModeBinding: Binding<FuelEntryMode> {
    Binding(
      get: { entryMode },
      set: { next in
        guard next != entryMode else { return }
        if next == .consumption, let preview {
          consumptionText = Format.editableNumber(
            preview.fuelConsumption)
        }
        if next == .remaining, let resolvedFuelRemaining {
          fuelRemainingText = Format.editableNumber(
            preference == .liters
              ? resolvedFuelRemaining
              : data.settings.tankCapacity == 0
                ? 0
                : resolvedFuelRemaining
                  / data.settings.tankCapacity * 100)
        }
        withAnimation(Design.spring(reduceMotion: reduceMotion)) {
          entryMode = next
        }
        errorMessage = nil
      })
  }

  private var fuelPlaceholder: String {
    guard let latestTrip else {
      return preference == .liters ? "例如 35" : "例如 71"
    }
    if preference == .liters {
      return "上次 \(Format.fuel(latestTrip.fuelRemaining))"
    }
    let percent =
      data.settings.tankCapacity == 0
      ? 0
      : latestTrip.fuelRemaining / data.settings.tankCapacity * 100
    return "上次 \(Int(percent.rounded()))%"
  }

  private var previousFuelText: String? {
    guard let latestTrip else { return nil }
    if preference == .liters {
      return Format.fuel(latestTrip.fuelRemaining)
    }
    let percent =
      data.settings.tankCapacity == 0
      ? 0
      : latestTrip.fuelRemaining / data.settings.tankCapacity * 100
    return Format.percent(percent)
  }

  private var fuelInputHint: String? {
    if entryMode == .consumption, let resolvedFuelRemaining {
      let percent =
        data.settings.tankCapacity == 0
        ? 0
        : resolvedFuelRemaining / data.settings.tankCapacity * 100
      return "折算剩余油量：\(Format.fuel(resolvedFuelRemaining))（\(Format.percent(percent))）"
    }
    if !isInitialRecord, let preview {
      return
        "行驶 \(Format.kilometers(preview.distance))，油耗 \(Format.fuelConsumption(preview.fuelConsumption))"
    }
    if preference == .percent, let resolvedFuelRemaining {
      return "折算油量：\(Format.fuel(resolvedFuelRemaining))"
    }
    return nil
  }

  private var refuelSection: some View {
    VStack(alignment: .leading, spacing: 16) {
      SectionTitle(title: "中途加油", systemImage: "fuelpump")
      Toggle("本次加过油", isOn: refueledBinding)
        .font(.body.weight(.medium))
      if refueled {
        JournalField(
          label: "加油升数", text: $fuelAddedText,
          placeholder: "例如 20", suffix: "L"
        )
        .focused($focusedField, equals: "fuelAdded")
        JournalField(
          label: "加油总价", text: $fuelTotalCostText,
          placeholder: "例如 180", suffix: "¥"
        )
        .focused($focusedField, equals: "fuelCost")
        JournalField(
          label: "加油站（可选）", text: $stationText,
          placeholder: "例如 中石化", keyboard: .default
        )
        .focused($focusedField, equals: "station")
        if let added = Format.parseNumber(fuelAddedText),
          added > 0,
          let cost = Format.parseNumber(fuelTotalCostText)
        {
          StatRow(
            title: "自动计算油价",
            value: Format.fuelPrice(cost / added))
        }
      }
    }
    .page()
  }

  private var refueledBinding: Binding<Bool> {
    Binding(
      get: { refueled },
      set: { next in
        withAnimation(Design.spring(reduceMotion: reduceMotion)) {
          refueled = next
        }
        if !next {
          fuelAddedText = ""
          fuelTotalCostText = ""
        }
      })
  }

  private func previewCard(_ preview: TripCalculationResult) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      SectionTitle(title: "行程小票预览", systemImage: "doc.text")
      StatRow(title: "本次行驶", value: Format.kilometers(preview.distance))
      StatRow(title: "消耗燃油", value: Format.fuel(preview.fuelUsed))
      StatRow(title: "平均油耗", value: Format.fuelConsumption(preview.fuelConsumption))
      Divider()
      HStack(alignment: .firstTextBaseline) {
        Text("预计油费")
        Spacer()
        Text(Format.money(preview.cost)).font(.custom("Baskerville-Bold", size: 32))
      }
    }.page()
  }

  private var saveButton: some View {
    VStack(spacing: 10) {
      Button {
        save()
      } label: {
        Label(
          editingTrip != nil ? "保存修改" : isInitialRecord ? "完成建档" : "保存行程",
          systemImage: "checkmark.circle.fill"
        )
        .font(.headline)
        .frame(maxWidth: .infinity)
        .frame(height: 54)
      }
      .buttonStyle(.glassProminent)
      .accessibilityHint(
        validationError.map { "当前无法保存：\($0)" } ?? "保存这条记录")
      if let validationError, !odometerText.isEmpty {
        Text(validationError)
          .font(.caption)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
    }
  }

  private func save() {
    focusedField = nil
    if let validationError {
      errorMessage = validationError
      errorCount += 1
      return
    }
    do {
      let nextData: WayJournalData
      if let editingTrip {
        nextData = try StoreOperations.editTrip(
          data: data, tripID: editingTrip.id, input: input)
        journal.commitData(nextData, message: "行程已更新。")
      } else {
        nextData = try StoreOperations.saveTrip(
          data: data, input: input)
        journal.commitData(
          nextData,
          message: isInitialRecord ? "初始数据已保存。" : "行程已保存。")
      }
      if let issue = journal.saveError {
        errorMessage = issue
        errorCount += 1
        return
      }
      if editingTrip == nil, autoPrint, let added = nextData.trips.last, added.distance > 0 {
        receipt = TicketBook(data: nextData, includePeriods: false).trips.first { $0.id == added.id }
        journal.dismissNotice()
      }
      errorMessage = nil
      saveCount += 1
      if editingTrip != nil {
        onFinish?()
        dismiss()
      } else {
        resetForm()
      }
    } catch let error as JournalError {
      errorMessage = error.message
      errorCount += 1
    } catch {
      errorMessage = "暂时无法保存，请检查输入。"
      errorCount += 1
    }
  }

  private func resetForm() {
    date = Date()
    odometerText = ""
    fuelRemainingText = ""
    consumptionText = ""
    entryMode = .remaining
    historicalCostText = ""
    initialPriceText = ""
    refueled = false
    fuelAddedText = ""
    fuelTotalCostText = ""
    stationText = ""
    noteText = ""
  }
}
