import ImageIO
import Observation
import SwiftUI
import UIKit

/// User-chosen app background image. Stored once in Application
/// Support (downscaled, so decoding stays cheap) and rendered fixed
/// behind every tab; page content scrolls over it.
enum BackgroundTextStyle: String, CaseIterable, Sendable {
  case auto
  case white
  case black

  var label: String {
    switch self {
    case .auto: "自动"
    case .white: "白色"
    case .black: "黑色"
    }
  }
}

@MainActor
@Observable
final class BackgroundStore {
  private(set) var image: UIImage?
  /// Mean luminance (0...1) of the current image, for auto text.
  private(set) var averageLuminance: Double = 0.5
  var textStyle: BackgroundTextStyle {
    didSet {
      UserDefaults.standard.set(
        textStyle.rawValue, forKey: Self.textStyleKey)
      applyBarTextColors()
    }
  }
  /// Overlay strength over the image so text stays readable.
  var dimming: Double {
    didSet {
      UserDefaults.standard.set(dimming, forKey: Self.dimmingKey)
    }
  }

  @ObservationIgnored
  private let fileURL: URL

  private static let dimmingKey = "backgroundDimming"
  private static let textStyleKey = "backgroundTextStyle"

  init() {
    let support =
      FileManager.default.urls(
        for: .applicationSupportDirectory, in: .userDomainMask
      ).first ?? FileManager.default.temporaryDirectory
    let directory = support.appendingPathComponent(
      "WayJournal", isDirectory: true)
    fileURL = directory.appendingPathComponent("background.jpg")
    let stored = UserDefaults.standard.double(forKey: Self.dimmingKey)
    dimming =
      UserDefaults.standard.object(forKey: Self.dimmingKey) == nil
      ? 0.35 : min(max(stored, 0), 0.8)
    textStyle =
      BackgroundTextStyle(
        rawValue: UserDefaults.standard.string(
          forKey: Self.textStyleKey) ?? "") ?? .auto
    if let data = try? Data(contentsOf: fileURL) {
      image = UIImage(data: data)
      averageLuminance = Self.luminance(of: data)
    }
    applyBarTextColors()
  }

  var hasImage: Bool { image != nil }

  func setImage(from data: Data) -> Bool {
    guard let downscaled = Self.downscaledJPEG(from: data) else {
      return false
    }
    do {
      try FileManager.default.createDirectory(
        at: fileURL.deletingLastPathComponent(),
        withIntermediateDirectories: true)
      try downscaled.write(to: fileURL, options: .atomic)
    } catch {
      return false
    }
    image = UIImage(data: downscaled)
    averageLuminance = Self.luminance(of: downscaled)
    applyBarTextColors()
    return image != nil
  }

  func clearImage() {
    try? FileManager.default.removeItem(at: fileURL)
    image = nil
    applyBarTextColors()
  }

  /// Colour for text that sits directly on the background image
  /// (navigation titles, tab labels, list section headers). Cards
  /// and materials are deliberately untouched. Nil when no image
  /// is set, so system colours apply.
  var resolvedTextColor: Color? {
    guard image != nil else { return nil }
    switch textStyle {
    case .white: return .white
    case .black: return .black
    case .auto: return averageLuminance < 0.5 ? .white : .black
    }
  }

  /// Navigation/tab bar text follows the same colour, via the
  /// appearance proxies so bar materials stay system-standard.
  func applyBarTextColors() {
    let uiColor: UIColor? = resolvedTextColor.map { UIColor($0) }
    let attributes: [NSAttributedString.Key: Any]? = uiColor.map {
      [.foregroundColor: $0]
    }
    UINavigationBar.appearance().titleTextAttributes = attributes
    UINavigationBar.appearance().largeTitleTextAttributes = attributes
    UITabBar.appearance().unselectedItemTintColor =
      uiColor?.withAlphaComponent(0.75)
  }

  /// Sample the image at 32x32 and average perceived luminance.
  private static func luminance(of data: Data) -> Double {
    guard
      let source = CGImageSourceCreateWithData(data as CFData, nil),
      let thumbnail = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: 32,
        ] as CFDictionary)
    else { return 0.5 }
    let width = thumbnail.width
    let height = thumbnail.height
    guard width > 0, height > 0 else { return 0.5 }
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    guard
      let context = CGContext(
        data: &pixels, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return 0.5 }
    context.draw(
      thumbnail,
      in: CGRect(x: 0, y: 0, width: width, height: height))
    var total = 0.0
    for index in stride(from: 0, to: pixels.count, by: 4) {
      total +=
        0.299 * Double(pixels[index])
        + 0.587 * Double(pixels[index + 1])
        + 0.114 * Double(pixels[index + 2])
    }
    return total / Double(width * height) / 255
  }

  /// Decode at most ~1800px on the long edge and re-encode as JPEG,
  /// so a full-resolution photo never sits in memory or on disk.
  private static func downscaledJPEG(from data: Data) -> Data? {
    guard
      let source = CGImageSourceCreateWithData(data as CFData, nil)
    else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: 1800,
    ]
    guard
      let thumbnail = CGImageSourceCreateThumbnailAtIndex(
        source, 0, options as CFDictionary)
    else { return nil }
    return UIImage(cgImage: thumbnail).jpegData(
      compressionQuality: 0.85)
  }
}
