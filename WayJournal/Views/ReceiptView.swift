import AVFAudio
import Photos
import SwiftUI
import UIKit

struct ReceiptView: View {
  let ticket: TravelReceipt
  var printing = false

  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage("printerSound") private var printerSound = true
  @State private var playing: AVAudioPlayer?
  @State private var revealed = false
  @State private var stamped = false
  @State private var torn = false
  @State private var atTop = true
  @State private var drag: CGFloat = 0
  @State private var includeNote = false
  @State private var sharing: SharedPicture?
  @State private var saving = false
  @State private var saved = false
  @State private var problem: String?

  private var hasNote: Bool {
    ticket.edition == .trip && !ticket.last.note.isEmpty
  }

  var body: some View {
    ZStack {
      ScrollView {
        TicketPaper(ticket: ticket, stamped: stamped, includeNote: includeNote)
          .frame(maxWidth: 370)
          .mask {
            GeometryReader { geometry in
              Rectangle().frame(height: geometry.size.height * (revealed ? 1 : 0))
            }
          }
          .shadow(color: .black.opacity(0.17), radius: 2, y: 2)
          .shadow(color: .black.opacity(0.23), radius: 15, x: 3, y: 11)
          .compositingGroup()
          .rotationEffect(.degrees(reduceMotion ? 0 : Double(drag) / 40), anchor: .topLeading)
          .offset(y: reduceMotion ? 0 : drag)
          .padding(.horizontal, 24)
          .padding(.vertical, 18)
          .frame(maxWidth: .infinity)
      }
      .safeAreaPadding(.top, 54)
      .safeAreaPadding(.bottom, 88)
      .scrollIndicators(.hidden)
      .scrollBounceBehavior(.always, axes: .vertical)
      .defaultScrollAnchor(.center, for: .alignment)
      .onScrollGeometryChange(for: Bool.self) { geo in
        geo.contentOffset.y + geo.contentInsets.top <= 1
      } action: { _, value in
        atTop = value
      }
      .simultaneousGesture(tearGesture)
      .scrollClipDisabled()
      controls.frame(maxHeight: .infinity, alignment: .top)
      VStack(spacing: 8) {
        Button {
          Task { await savePicture() }
        } label: {
          Label(saved ? "已存入相册" : "保存图片",
                systemImage: saved ? "checkmark" : "square.and.arrow.down")
            .frame(minWidth: 165, minHeight: 34)
        }
        .buttonStyle(.glass).controlSize(.large)
        .disabled(!stamped || torn || saving || saved)
        Text(drag > 72 ? "松手撕下" : "下拉撕下 · 已收进票夹")
          .font(.caption).foregroundStyle(.white)
          .accessibilityHidden(true)
      }
      .padding(.bottom, 8)
      .frame(maxHeight: .infinity, alignment: .bottom)
    }
    .background {
      RoadArtwork(scene: ticket.scene)
        .scaleEffect(1.15).blur(radius: 22)
        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.45)],
                                startPoint: .center, endPoint: .bottom))
        .clipped()
        .ignoresSafeArea()
    }
    .opacity(torn ? 0 : 1)
    .allowsHitTesting(!torn)
    .presentationBackground(.clear)
    .task { await presentTicket() }
    .onDisappear { playing?.stop() }
    .sensoryFeedback(.impact(weight: .medium), trigger: torn)
    .sensoryFeedback(.success, trigger: stamped) { _, new in new && printing }
    .sheet(item: $sharing) { PictureShare(image: $0.image) }
    .alert("无法导出", isPresented: Binding(
      get: { problem != nil }, set: { if !$0 { problem = nil } })
    ) { Button("好", role: .cancel) {} } message: { Text(problem ?? "") }
  }

  private var controls: some View {
    HStack(spacing: 12) {
      Button { dismiss() } label: {
        Image(systemName: "xmark").frame(width: 26, height: 30)
      }
      .accessibilityLabel("关闭")
      Spacer()
      if hasNote {
        Button {
          includeNote.toggle()
          saved = false
        } label: {
          Image(systemName: includeNote ? "note.text.badge.plus" : "note.text")
            .frame(width: 26, height: 30)
        }
        .accessibilityLabel(includeNote ? "从小票移除备注" : "在小票和导出图片中显示备注")
        .disabled(!stamped || saving)
      }
      Button {
        if let image = render() { sharing = SharedPicture(image: image) }
      } label: {
        Image(systemName: "square.and.arrow.up").frame(width: 26, height: 30)
      }
      .accessibilityLabel("分享小票")
      .disabled(!stamped || torn || saving)
    }
    .buttonStyle(.glass)
    .buttonBorderShape(.circle)
    .padding(.horizontal, 20)
    .padding(.top, 6)
  }

  private var tearGesture: some Gesture {
    DragGesture(minimumDistance: 10)
      .onChanged { value in
        guard !saving, stamped, !torn, atTop else { return }
        drag = min(max(0, value.translation.height * 0.72), 145)
      }
      .onEnded { _ in
        guard !torn else { return }
        guard drag > 72, !saving else {
          withAnimation(.snappy) { drag = 0 }
          return
        }
        // Fade the backdrop in place. A second modal slide would carry
        // the blurred artwork across the tab bar after the paper is gone.
        withAnimation(.easeOut(duration: reduceMotion ? 0.15 : 0.26), completionCriteria: .removed) {
          torn = true
          drag = 340
        } completion: {
          var transaction = Transaction()
          transaction.disablesAnimations = true
          withTransaction(transaction) { dismiss() }
        }
      }
  }

  private func presentTicket() async {
    guard !revealed else { return }
    guard printing && !reduceMotion else {
      revealed = true
      stamped = true
      return
    }
    do {
      try await Task.sleep(for: .milliseconds(180))
      if printerSound, let url = Bundle.main.url(forResource: "Feed", withExtension: "wav") {
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        playing = try? AVAudioPlayer(contentsOf: url)
        playing?.volume = 0.55
        playing?.play()
      }
      withAnimation(.linear(duration: 0.8)) { revealed = true }
      try await Task.sleep(for: .milliseconds(840))
      withAnimation(.spring(duration: 0.26, bounce: 0.32)) { stamped = true }
    } catch {
      revealed = true
      stamped = true
    }
  }

  private func render() -> UIImage? {
    guard let image = ReceiptExport.image(ticket, includeNote: includeNote) else {
      problem = "图片生成失败，请稍后重试。"
      return nil
    }
    return image
  }

  private func savePicture() async {
    guard !saving else { return }
    saving = true
    defer { saving = false }
    guard Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryAddUsageDescription") != nil else {
      problem = "当前安装包缺少相册权限说明，请通过分享按钮存入文件。"
      return
    }
    let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    guard access == .authorized || access == .limited else {
      problem = "请在系统设置中允许添加照片，或使用右上角分享按钮存入文件。"
      return
    }
    guard let bytes = render()?.pngData() else {
      problem = "无法生成图片，请稍后重试。"
      return
    }
    do {
      try await ReceiptExport.write(bytes)
      saved = true
    } catch {
      problem = error.localizedDescription
    }
  }
}

enum ReceiptExport {
  @MainActor
  static func image(_ ticket: TravelReceipt, includeNote: Bool) -> UIImage? {
    let paper = TicketPaper(ticket: ticket, stamped: true, includeNote: includeNote)
      .environment(\.dynamicTypeSize, .large)
      .environment(\.locale, Locale(identifier: "zh_CN"))
      .frame(width: 354)
      .padding(22)
      .background(Color(red: 0.08, green: 0.22, blue: 0.20))
    let renderer = ImageRenderer(content: paper)
    renderer.scale = 3
    return renderer.uiImage
  }

  // PhotoKit runs the change block on its own queue. Never inherit the
  // SwiftUI view's main actor or capture the view inside that block.
  nonisolated static func write(_ bytes: Data) async throws {
    let changes: @Sendable () -> Void = {
      PHAssetCreationRequest.forAsset().addResource(with: .photo, data: bytes, options: nil)
    }
    try await PHPhotoLibrary.shared().performChanges(changes)
  }
}

private struct SharedPicture: Identifiable {
  let id = UUID()
  let image: UIImage
}

private struct PictureShare: UIViewControllerRepresentable {
  let image: UIImage
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: [image], applicationActivities: nil)
  }
  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
