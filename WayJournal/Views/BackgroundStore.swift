import ImageIO
import Observation
import SwiftUI
import UIKit

/// User-chosen app background image. Stored once in Application
/// Support (downscaled, so decoding stays cheap) and rendered fixed
/// behind every tab; page content scrolls over it.
@MainActor
@Observable
final class BackgroundStore {
  private(set) var image: UIImage?
  /// Overlay strength over the image so text stays readable.
  var dimming: Double {
    didSet {
      UserDefaults.standard.set(dimming, forKey: Self.dimmingKey)
    }
  }

  @ObservationIgnored
  private let fileURL: URL

  private static let dimmingKey = "backgroundDimming"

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
    if let data = try? Data(contentsOf: fileURL) {
      image = UIImage(data: data)
    }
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
    return image != nil
  }

  func clearImage() {
    try? FileManager.default.removeItem(at: fileURL)
    image = nil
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
