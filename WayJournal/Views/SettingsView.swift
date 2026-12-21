import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
  @Environment(\.journalBottomClearance) private var barClearance
  @Environment(JournalStore.self) private var journal
  @Environment(BackgroundStore.self) private var background
  @Environment(SyncStore.self) private var sync
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  @State private var section = 0
  @AppStorage("clearTabBar") private var clearTabBar = true
  @AppStorage("journalCover") private var cover = "auto"
  @AppStorage("printTickets") private var autoPrint = true
  @AppStorage("printerSound") private var sound = true
  @State private var carNameText = ""
  @State private var isAddVehiclePresented = false
  @State private var vehiclePendingDelete: WayJournalData?
  @State private var isImporterPresented = false
  @State private var isPasteImportPresented = false
  @State private var isSourceDataPresented = false
  @State private var exportDocument: JSONExportDocument?
  @State private var exportFileName = Format.exportFileName()
  @State private var isExporterPresented = false
  @State private var importError: String?
  @State private var shareURL: URL?
  @State private var backgroundPickerItem: PhotosPickerItem?
  @State private var syncRequest: SyncFilePicker.Request?
  @State private var pending: SyncStore.Preview?
  @State private var pickedURL: URL?

  private var data: WayJournalData { journal.data }

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: Design.cardSpacing) {
          JournalCover(scene: RoadScene(rawValue: cover) ?? .cover(at: Date()),
                       title: data.settings.carName, chapter: "手册设置",
                       detail: "油箱 " + Format.fuel(data.settings.tankCapacity) + "  ·  " + String(journal.store.vehicles.count) + " 辆车")
          Picker("设置分类", selection: $section) {
            Text("外观").tag(0)
            Text("车辆").tag(1)
            Text("同步与数据").tag(2)
          }.pickerStyle(.segmented)
          switch section {
          case 0: appearanceCard
          case 1:
            vehiclesCard
            currentVehicleCard
          default:
            syncCard
            dataCard
            aboutCard
          }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
      }
      .safeAreaPadding(.bottom, barClearance)
      .journalBackground()
      .navigationTitle("设置")
      .navigationBarTitleDisplayMode(.inline)
      .scrollDismissesKeyboard(.interactively)
      .onAppear {
        carNameText = data.settings.carName
        refreshShareFile()
      }
      .onChange(of: journal.store) { _, _ in
        carNameText = data.settings.carName
        refreshShareFile()
      }
      .onChange(of: backgroundPickerItem) { _, item in
        guard let item else { return }
        Task {
          if let data = try? await item.loadTransferable(
            type: Data.self),
            background.setImage(from: data)
          {
            journal.showNotice("背景图已更新。")
          } else {
            journal.showNotice("这张图片无法用作背景图。")
          }
          backgroundPickerItem = nil
        }
      }
      .sheet(isPresented: $isAddVehiclePresented) {
        AddVehicleSheet()
      }
      .sheet(isPresented: $isPasteImportPresented) {
        PasteImportSheet { text in
          importJSON(text: text)
        }
      }
      .sheet(isPresented: $isSourceDataPresented) {
        SourceDataSheet(vehicle: data)
      }
      .fileImporter(
        isPresented: $isImporterPresented,
        allowedContentTypes: [.json],
        allowsMultipleSelection: false
      ) { result in
        handleImport(result)
      }
      .fileExporter(
        isPresented: $isExporterPresented,
        document: exportDocument,
        contentType: .json,
        defaultFilename: exportFileName
      ) { result in
        switch result {
        case .success:
          journal.showNotice("JSON 已导出。")
        case .failure:
          journal.showNotice("导出已取消或失败。")
        }
      }
      .alert(
        vehiclePendingDelete.map {
          "删除“\($0.settings.carName)”？"
        } ?? "删除车辆？",
        isPresented: Binding(
          get: { vehiclePendingDelete != nil },
          set: { if !$0 { vehiclePendingDelete = nil } })
      ) {
        Button("取消", role: .cancel) {
          vehiclePendingDelete = nil
        }
        Button("确认删除", role: .destructive) {
          if let vehiclePendingDelete {
            deleteVehicle(vehiclePendingDelete)
          }
          vehiclePendingDelete = nil
        }
      } message: {
        Text("这辆车的全部行程和加油记录都会一并删除，且无法撤销。")
      }
    }
  }

  // MARK: Appearance

  private var appearanceCard: some View {
    VStack(alignment: .leading, spacing: 14) {
      SectionTitle(title: "手册与小票", systemImage: "book")
      Toggle("通透底栏", isOn: $clearTabBar)
      Text("竖屏 iPhone 上使用清透玻璃。开启降低透明度或使用辅助大字时跟随系统。")
        .font(.caption).foregroundStyle(.secondary)
      Divider()
      Toggle("保存行程后出示小票", isOn: $autoPrint)
      Toggle("出单音效", isOn: $sound).disabled(!autoPrint)
      Divider()
      SectionTitle(title: "首页封面", systemImage: "photo")
      if !background.hasImage {
        Toggle("随时段和季节变化", isOn: Binding(
          get: { cover == "auto" },
          set: { cover = $0 ? "auto" : RoadScene.cover(at: Date()).rawValue }))
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 114), spacing: 10)], spacing: 12) {
          ForEach(RoadScene.allCases, id: \.rawValue) { scene in
            Button { cover = scene.rawValue } label: {
              VStack(spacing: 6) {
                SceneStrip(scene: scene).frame(height: 88)
                  .clipShape(RoundedRectangle(cornerRadius: 12))
                HStack(spacing: 3) {
                  if scene.rawValue == cover { Image(systemName: "checkmark.circle.fill") }
                  Text(scene.title)
                }.font(.footnote)
              }
            }.buttonStyle(.plain)
              .accessibilityAddTraits(cover == scene.rawValue ? .isSelected : [])
          }
        }
      }
      if let image = background.image {
        Image(uiImage: image)
          .resizable()
          .scaledToFill()
          .frame(height: 140)
          .frame(maxWidth: .infinity)
          .clipShape(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
          )
          .accessibilityLabel("当前背景图预览")
      }
      Text(
        background.hasImage
          ? "背景图固定在所有页面后方，不随页面滚动。"
          : "选择一张图片作为所有页面的固定背景，不随页面滚动。"
      )
      .font(.footnote)
      .foregroundStyle(.secondary)

      if background.hasImage {
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text("遮罩强度")
              .font(.subheadline)
            Spacer()
            Text("\(Int(background.dimming * 100))%")
              .font(.subheadline.monospacedDigit())
              .foregroundStyle(.secondary)
          }
          Slider(value: Bindable(background).dimming, in: 0...0.8)
            .accessibilityLabel("背景图遮罩强度")
        }

        VStack(alignment: .leading, spacing: 6) {
          Text("背景上的文字")
            .font(.subheadline)
          Picker(
            "背景上的文字",
            selection: Bindable(background).textStyle
          ) {
            ForEach(BackgroundTextStyle.allCases, id: \.self) { style in
              Text(style.label).tag(style)
            }
          }
          .pickerStyle(.segmented)
          Text("自动会按背景图明暗切换白色/黑色文字；也可以手动固定。")
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
      }

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
        spacing: 12
      ) {
        let pickerTitle = background.hasImage ? "更换背景图" : "选择背景图"
        PhotosPicker(
          selection: $backgroundPickerItem, matching: .images
        ) {
          Label(
            pickerTitle,
            systemImage: "photo.badge.plus"
          )
          .font(.subheadline.weight(.medium))
          .frame(maxWidth: .infinity, minHeight: 44)
          .background(
            .thinMaterial,
            in: RoundedRectangle(
              cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
        if background.hasImage {
          actionButton(title: "移除背景图", systemImage: "trash") {
            background.clearImage()
            journal.showNotice("背景图已移除。")
          }
        }
      }
    }
    .page()
  }

  // MARK: Vehicles

  private var vehiclesCard: some View {
    VStack(alignment: .leading, spacing: 14) {
      SectionTitle(title: "车辆切换", systemImage: "car.side")
      VStack(spacing: 8) {
        ForEach(journal.store.vehicles, id: \.settings.id) { vehicle in
          vehicleRow(vehicle)
        }
      }
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
        spacing: 12
      ) {
        actionButton(
          title: "新增车辆", systemImage: "plus.circle"
        ) {
          isAddVehiclePresented = true
        }
        actionButton(
          title: "备份当前车辆", systemImage: "doc.on.doc"
        ) {
          journal.commit(
            StoreOperations.backupActiveVehicle(
              store: journal.store),
            message: "当前车辆已备份。")
        }
        actionButton(
          title: "删除当前车辆", systemImage: "trash",
          tint: .red,
          disabled: journal.store.vehicles.count <= 1
        ) {
          vehiclePendingDelete = data
        }
      }
      if journal.store.vehicles.count <= 1 {
        Text("至少需要保留一辆车。")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .page()
  }

  private func vehicleRow(_ vehicle: WayJournalData) -> some View {
    let isActive = vehicle.settings.id == journal.store.activeVehicleID
    return HStack(spacing: 12) {
      Button {
        withAnimation(Design.spring(reduceMotion: reduceMotion)) {
          journal.switchVehicle(id: vehicle.settings.id)
        }
      } label: {
        HStack(spacing: 12) {
          Image(
            systemName: isActive
              ? "checkmark.circle.fill" : "circle"
          )
          .foregroundStyle(
            isActive ? Color.accentColor : Color.secondary
          )
          .accessibilityHidden(true)
          VStack(alignment: .leading, spacing: 2) {
            Text(vehicle.settings.carName)
              .font(.body.weight(isActive ? .semibold : .regular))
              .lineLimit(1)
            Text(
              "油箱 \(Format.fuel(vehicle.settings.tankCapacity)) · \(vehicle.trips.count) 条行程 · \(vehicle.fuelRecords.count) 条加油"
            )
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
          }
          Spacer(minLength: 4)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(PressableButtonStyle())
      .accessibilityLabel(
        "\(vehicle.settings.carName)\(isActive ? "，当前车辆" : "")"
      )
      .accessibilityHint(isActive ? "" : "点按切换到这辆车")

      if journal.store.vehicles.count > 1 {
        Button(role: .destructive) {
          vehiclePendingDelete = vehicle
        } label: {
          Image(systemName: "trash")
            .frame(width: 36, height: 36)
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel("删除\(vehicle.settings.carName)")
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .background(
      isActive
        ? Color.accentColor.opacity(0.1)
        : Color.primary.opacity(0.04),
      in: RoundedRectangle(cornerRadius: 16, style: .continuous))
  }

  // MARK: Current vehicle

  private var currentVehicleCard: some View {
    VStack(alignment: .leading, spacing: 16) {
      SectionTitle(title: "车辆基础信息", systemImage: "car.side")
      JournalField(
        label: "车辆名称", text: $carNameText,
        placeholder: "我的汽车", keyboard: .default)
      Button {
        let next = StoreOperations.renameActiveVehicle(
          data: data, carName: carNameText)
        journal.commitData(next, message: "车辆设置已更新。")
      } label: {
        Label("保存车辆名称", systemImage: "checkmark.circle")
          .frame(maxWidth: .infinity)
          .frame(height: 48)
      }
      .buttonStyle(.glass)
      .disabled(
        carNameText.trimmingCharacters(
          in: .whitespacesAndNewlines) == data.settings.carName)

      StatRow(
        title: "油箱容量",
        value: Format.fuel(data.settings.tankCapacity))
      Text("油箱容量在新增车辆时确定，后续不可修改。")
        .font(.caption)
        .foregroundStyle(.secondary)

      VStack(alignment: .leading, spacing: 8) {
        Text("油量录入偏好")
          .font(.subheadline.weight(.medium))
        Picker(
          "油量录入偏好",
          selection: Binding(
            get: { data.settings.fuelInputPreference },
            set: { next in
              var updated = data
              updated.settings.fuelInputPreference = next
              updated.settings.updatedAt = ISODate.string(
                from: Date())
              journal.commitData(
                updated, message: "录入偏好已更新。")
            })
        ) {
          ForEach(FuelInputPreference.allCases, id: \.self) {
            option in
            Text(option.title).tag(option)
          }
        }
        .pickerStyle(.segmented)
      }

      if let snapshot = data.settings.initialSnapshot {
        Divider()
        VStack(alignment: .leading, spacing: 8) {
          Text("初始状态")
            .font(.subheadline.weight(.semibold))
          StatRow(
            title: "初始总里程",
            value: Format.kilometers(snapshot.odometer))
          StatRow(
            title: "初始剩余油量",
            value: Format.fuel(snapshot.fuelRemaining))
          StatRow(
            title: "以前加油总花费",
            value: Format.money(snapshot.historicalFuelTotalCost))
          StatRow(
            title: "以前油价估算",
            value: Format.fuelPrice(snapshot.historicalFuelPrice))
        }
      }
    }
    .page()
  }

  // MARK: iCloud sync

  private var syncCard: some View {
    VStack(alignment: .leading, spacing: 14) {
      SectionTitle(title: "iCloud 同步", systemImage: "icloud")
      Text(
        "同步通过 iCloud Drive 里的一个文件完成：第一台设备点「创建同步文件」存到 iCloud Drive，其他设备点「选择已有同步文件」选同一个文件。之后本地每次保存自动写出，打开 App 自动检查更新；按行程和加油记录合并，冲突时暂停写入。删除车辆不会同步到其他设备。"
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)

      StatRow(title: "同步状态", value: sync.statusText)
      if let folderName = sync.folderName {
        StatRow(title: "同步文件", value: folderName)
      }

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
        spacing: 12
      ) {
        actionButton(
          title: "创建同步文件", systemImage: "icloud.and.arrow.up"
        ) {
          if let url = sync.makeExportFile(store: journal.store) {
            syncRequest = .create(url)
          } else { journal.showNotice("无法生成同步文件。") }
        }
        actionButton(
          title: "选择已有同步文件", systemImage: "icloud.and.arrow.down"
        ) {
          syncRequest = .pick
        }
        if sync.isEnabled {
          actionButton(
            title: "立即同步", systemImage: "arrow.triangle.2.circlepath"
          ) {
            sync.syncNow()
          }
          actionButton(title: "关闭同步", systemImage: "icloud.slash") {
            sync.disable()
            journal.showNotice("同步已关闭，本地数据保留。")
          }
        }
      }
    }
    .page()
    .sheet(item: $syncRequest, onDismiss: {
      guard let url = pickedURL else { return }
      pickedURL = nil
      pending = sync.inspect(url)
    }) { request in
      SyncFilePicker(request: request) { url in
        pickedURL = url
        syncRequest = nil
      }.ignoresSafeArea()
    }
    .alert("确认连接同步文件", isPresented: Binding(
      get: { pending != nil }, set: { if !$0 { pending = nil } }
    ), presenting: pending) { preview in
      Button("连接并合并") { sync.connect(preview) }
      Button("取消", role: .cancel) {}
    } message: { preview in
      let cars = preview.file.store.vehicles
      Text("\(preview.url.lastPathComponent)\n\(cars.count) 辆车 · \(cars.reduce(0) { $0 + $1.trips.count }) 条行程记录\n合并会更新本机和所选文件。")
    }
  }

  // MARK: Data

  private var dataCard: some View {
    VStack(alignment: .leading, spacing: 14) {
      SectionTitle(title: "数据", systemImage: "externaldrive")
      Text(
        "数据保存在本机，可通过上方 iCloud 文件夹同步。导出格式与 Web 版一致，可互相导入；导入会新增为车辆，不会覆盖现有数据。"
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
        spacing: 12
      ) {
        actionButton(
          title: "导出全部 JSON", systemImage: "square.and.arrow.down"
        ) {
          exportStore()
        }
        actionButton(
          title: "导出当前车辆", systemImage: "car.side"
        ) {
          exportVehicle()
        }
        actionButton(
          title: "导入为新车", systemImage: "square.and.arrow.up"
        ) {
          importError = nil
          isImporterPresented = true
        }
        actionButton(
          title: "粘贴 JSON 导入", systemImage: "doc.on.clipboard"
        ) {
          importError = nil
          isPasteImportPresented = true
        }
        if let shareURL {
          ShareLink(item: shareURL) {
            actionLabel(
              title: "分享全部 JSON",
              systemImage: "square.and.arrow.up.on.square")
          }
          .buttonStyle(PressableButtonStyle())
        }
        actionButton(
          title: "查看源数据", systemImage: "curlybraces"
        ) {
          isSourceDataPresented = true
        }
      }

      if let importError {
        WarningBanner(message: importError, isError: true)
      }
      if let saveError = journal.saveError {
        WarningBanner(message: saveError, isError: true)
      }
    }
    .page()
  }

  private var aboutCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      SectionTitle(title: "说明", systemImage: "info.circle")
      Text(
        "本 App 不会自动连接汽车数据。你需要在每次行驶结束后，手动从汽车 App 中读取总里程，以及剩余油量或本次百公里油耗并录入。本 App 根据两次记录之间的差值估算行驶里程、耗油量和油费。"
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)
      StatRow(
        title: "车辆数量", value: "\(journal.store.vehicles.count) 辆")
      StatRow(
        title: "当前车辆行程", value: "\(data.trips.count) 条")
      StatRow(
        title: "当前车辆加油", value: "\(data.fuelRecords.count) 条")
    }
    .page()
  }

  // MARK: Helpers

  private func actionButton(
    title: String, systemImage: String, tint: Color = .primary,
    disabled: Bool = false, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      actionLabel(title: title, systemImage: systemImage, tint: tint)
    }
    .buttonStyle(PressableButtonStyle())
    .disabled(disabled)
    .opacity(disabled ? 0.45 : 1)
  }

  private func actionLabel(
    title: String, systemImage: String, tint: Color = .primary
  ) -> some View {
    Label(title, systemImage: systemImage)
      .font(.subheadline.weight(.medium))
      .foregroundStyle(tint)
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      .frame(maxWidth: .infinity)
      .frame(height: 50)
      .glassEffect(
        .regular.interactive(),
        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
  }

  private func deleteVehicle(_ vehicle: WayJournalData) {
    do {
      let next = try StoreOperations.deleteVehicle(
        store: journal.store, vehicleID: vehicle.settings.id)
      journal.commit(next, message: "车辆已删除。")
    } catch let error as JournalError {
      journal.showNotice(error.message)
    } catch {
      journal.showNotice("删除失败，请重试。")
    }
  }

  private func exportStore() {
    do {
      exportDocument = JSONExportDocument(
        data: try JournalJSON.encodeStore(journal.store))
      exportFileName = Format.exportFileName()
      isExporterPresented = true
    } catch {
      journal.showNotice("导出失败，请重试。")
    }
  }

  private func exportVehicle() {
    do {
      exportDocument = JSONExportDocument(
        data: try JournalJSON.encodeVehicle(data))
      exportFileName = Format.vehicleExportFileName(
        carName: data.settings.carName)
      isExporterPresented = true
    } catch {
      journal.showNotice("导出失败，请重试。")
    }
  }

  private func refreshShareFile() {
    guard let data = try? JournalJSON.encodeStore(journal.store) else {
      shareURL = nil
      return
    }
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent(Format.exportFileName())
    do {
      try data.write(to: url, options: [.atomic])
      shareURL = url
    } catch {
      shareURL = nil
    }
  }

  private func handleImport(_ result: Result<[URL], Error>) {
    switch result {
    case .success(let urls):
      guard let url = urls.first else { return }
      let accessing = url.startAccessingSecurityScopedResource()
      defer {
        if accessing {
          url.stopAccessingSecurityScopedResource()
        }
      }
      guard let data = try? Data(contentsOf: url),
        let text = String(data: data, encoding: .utf8)
      else {
        importError = "请选择有效的 Way Journal JSON 文件。"
        return
      }
      importJSON(text: text)
    case .failure:
      importError = "请选择有效的 Way Journal JSON 文件。"
    }
  }

  private func importJSON(text: String) {
    guard let parsed = DataNormalization.parseStore(jsonText: text)
    else {
      importError = "请选择有效的 Way Journal JSON 文件。"
      return
    }
    importError = nil
    let count = parsed.vehicles.count
    journal.commit(
      StoreOperations.importVehicles(
        store: journal.store, parsed: parsed),
      message: "\(count) 辆车辆已导入。")
  }
}

// MARK: - Export document

struct JSONExportDocument: FileDocument {
  static var readableContentTypes: [UTType] { [.json] }

  var data: Data

  init(data: Data) {
    self.data = data
  }

  init(configuration: ReadConfiguration) throws {
    data = configuration.file.regularFileContents ?? Data()
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}

// MARK: - Add vehicle

struct AddVehicleSheet: View {
  @Environment(JournalStore.self) private var journal
  @Environment(BackgroundStore.self) private var background
  @Environment(SyncStore.self) private var sync
  @Environment(\.dismiss) private var dismiss

  @State private var carName = ""
  @State private var tankCapacityText = ""
  @State private var errorMessage: String?
  @State private var errorCount = 0
  @FocusState private var focusedField: String?

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(spacing: Design.cardSpacing) {
          VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "car.side")
              .font(.title)
              .frame(width: 52, height: 52)
              .background(.thinMaterial, in: Circle())
              .accessibilityHidden(true)
            Text("油箱容量创建后不可修改，请确认后再保存。")
              .font(.subheadline)
              .foregroundStyle(.secondary)
            JournalField(
              label: "车辆名称", text: $carName,
              placeholder: "例如 家用车", keyboard: .default
            )
            .focused($focusedField, equals: "name")
            JournalField(
              label: "油箱容量", text: $tankCapacityText,
              placeholder: "例如 50", suffix: "L"
            )
            .focused($focusedField, equals: "capacity")
          }
          .padding(20)
          .cardSurface()

          if let errorMessage {
            WarningBanner(message: errorMessage, isError: true)
          }

          Button {
            save()
          } label: {
            Label("新增车辆", systemImage: "plus.circle.fill")
              .font(.headline)
              .frame(maxWidth: .infinity)
              .frame(height: 54)
          }
          .buttonStyle(.glassProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
      }
      .journalBackground()
      .navigationTitle("新增车辆")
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
    .presentationDetents([.medium, .large])
  }

  private func save() {
    focusedField = nil
    guard let capacity = Format.parseNumber(tankCapacityText) else {
      errorMessage = "油箱容量必须大于 0。"
      errorCount += 1
      return
    }
    do {
      let next = try StoreOperations.addVehicle(
        store: journal.store, carName: carName,
        tankCapacity: capacity)
      journal.commit(next, message: "新车辆已创建。")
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

// MARK: - Paste import

private struct PasteImportSheet: View {
  @Environment(\.dismiss) private var dismiss
  var onImport: (String) -> Void

  @State private var text = ""
  @State private var errorMessage: String?

  var body: some View {
    NavigationStack {
      VStack(spacing: 16) {
        Text("粘贴 Web 版或本 App 导出的 JSON。导入会新增为车辆，不会覆盖现有数据。")
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
        TextEditor(text: $text)
          .font(.caption.monospacedDigit())
          .padding(10)
          .background(
            .thinMaterial,
            in: RoundedRectangle(
              cornerRadius: 18, style: .continuous)
          )
          .accessibilityLabel("JSON 文本")
        if let errorMessage {
          WarningBanner(message: errorMessage, isError: true)
        }
        Button {
          guard
            DataNormalization.parseStore(jsonText: text) != nil
          else {
            errorMessage = "请选择有效的 Way Journal JSON 文件。"
            return
          }
          onImport(text)
          dismiss()
        } label: {
          Label("导入为新车", systemImage: "square.and.arrow.up")
            .font(.headline)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
        }
        .buttonStyle(.glassProminent)
        .disabled(
          text.trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty)
      }
      .padding(16)
      .journalBackground()
      .navigationTitle("粘贴导入")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("取消") { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
          Button("粘贴") {
            if let pasted = UIPasteboard.general.string {
              text = pasted
              errorMessage = nil
            }
          }
        }
      }
    }
  }
}

// MARK: - Source data

private struct SourceDataSheet: View {
  @Environment(\.dismiss) private var dismiss
  var vehicle: WayJournalData

  private var sourceText: String {
    (try? JournalJSON.encodeVehicleText(vehicle)) ?? "源数据读取失败。"
  }

  var body: some View {
    NavigationStack {
      ScrollView {
        Text(sourceText)
          .font(.caption.monospacedDigit())
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(16)
          .background(
            .thinMaterial,
            in: RoundedRectangle(
              cornerRadius: 18, style: .continuous)
          )
          .padding(16)
      }
      .journalBackground()
      .navigationTitle("当前车辆源数据")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("关闭") { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
          Button {
            UIPasteboard.general.string = sourceText
          } label: {
            Label("复制", systemImage: "doc.on.doc")
          }
        }
      }
    }
  }
}

/// UIKit document picker for the sync file. Folder picking does
/// not complete on this sideloaded build (the picker's confirm
/// button stays unresponsive for whole iCloud Drive folders), so
/// sync binds to a single file: created via the save picker on the
/// first device, picked via the open picker on the others.
private struct SyncFilePicker: UIViewControllerRepresentable {
  enum Request: Identifiable {
    case create(URL)
    case pick
    var id: String {
      switch self {
      case .create: "create"
      case .pick: "open"
      }
    }
  }

  let request: Request
  var onPick: (URL?) -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator(onPick: onPick)
  }

  func makeUIViewController(context: Context)
    -> UIDocumentPickerViewController
  {
    let picker: UIDocumentPickerViewController
    switch request {
    case .create(let exportURL):
      picker = UIDocumentPickerViewController(
        forExporting: [exportURL], asCopy: false)
    case .pick:
      picker = UIDocumentPickerViewController(
        forOpeningContentTypes: [.data], asCopy: false)
    }
    picker.delegate = context.coordinator
    picker.allowsMultipleSelection = false
    return picker
  }

  func updateUIViewController(
    _ controller: UIDocumentPickerViewController, context: Context
  ) {}

  final class Coordinator: NSObject, UIDocumentPickerDelegate {
    private let onPick: (URL?) -> Void

    init(onPick: @escaping (URL?) -> Void) {
      self.onPick = onPick
    }

    func documentPicker(
      _ controller: UIDocumentPickerViewController,
      didPickDocumentsAt urls: [URL]
    ) {
      onPick(urls.first)
    }

    func documentPickerWasCancelled(
      _ controller: UIDocumentPickerViewController
    ) {
      onPick(nil)
    }
  }
}
