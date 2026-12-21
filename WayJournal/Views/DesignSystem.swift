import SwiftUI
import UIKit

// Native design system following the Emil Kowalski / Apple-design
// guidance: springs over fixed durations, interruptible motion, press
// feedback on everything tappable, numeric transitions for figures,
// and full respect for Reduce Motion and Dynamic Type.

enum Design {
  static let cornerRadius: CGFloat = 24
  static let cardSpacing: CGFloat = 16

  static func spring(reduceMotion: Bool) -> Animation {
    reduceMotion
      ? .easeOut(duration: 0.15)
      : .spring(response: 0.42, dampingFraction: 0.86)
  }

  static func snappySpring(reduceMotion: Bool) -> Animation {
    reduceMotion
      ? .easeOut(duration: 0.12)
      : .spring(response: 0.3, dampingFraction: 0.78)
  }
}

private struct BackgroundTextColorKey: EnvironmentKey {
  static let defaultValue: Color? = nil
}

extension EnvironmentValues {
  /// Colour for text directly on the background image, if any.
  var backgroundTextColor: Color? {
    get { self[BackgroundTextColorKey.self] }
    set { self[BackgroundTextColorKey.self] = newValue }
  }
}

extension View {
  /// Apply the background text colour to text that sits directly on
  /// the background image (not on cards).
  func backgroundText() -> some View {
    modifier(BackgroundTextModifier())
  }
}

private struct BackgroundTextModifier: ViewModifier {
  @Environment(\.backgroundTextColor) private var color

  func body(content: Content) -> some View {
    if let color {
      content.foregroundStyle(color)
    } else {
      content
    }
  }
}

extension View {
  /// App background: a soft parchment wash in light mode, the web
  /// version's deep navy in dark mode. Content sits on materials and
  /// Liquid Glass above it.
  func journalBackground() -> some View {
    background {
      JournalBackground()
        .ignoresSafeArea()
    }
  }

  /// Same Liquid Glass surface as the dashboard hero card, used by
  /// every card in the app.
  func cardSurface() -> some View {
    glassEffect(
      .regular,
      in: RoundedRectangle(cornerRadius: 28, style: .continuous))
  }

  /// Staggered entrance: rise + fade, one beat apart. Disabled under
  /// Reduce Motion (content simply appears).
  func staggeredEntrance(index: Int, appeared: Bool) -> some View {
    modifier(
      StaggeredEntrance(index: index, appeared: appeared))
  }
}

private struct JournalBackground: View {
  @Environment(\.colorScheme) private var colorScheme
  @Environment(BackgroundStore.self) private var background

  var body: some View {
    if let image = background.image {
      // Fixed to the screen: page content scrolls over it.
      Image(uiImage: image)
        .resizable()
        .scaledToFill()
        .overlay {
          (colorScheme == .dark ? Color.black : Color.white)
            .opacity(background.dimming)
        }
        .clipped()
    } else {
      gradient
    }
  }

  private var gradient: some View {
    LinearGradient(
      colors: colorScheme == .dark
        ? [
          Color(red: 0.03, green: 0.07, blue: 0.11),
          Color(red: 0.01, green: 0.02, blue: 0.04),
        ]
        : [
          Color(red: 0.98, green: 0.955, blue: 0.90),
          Color(red: 0.88, green: 0.93, blue: 0.91),
        ],
      startPoint: .top,
      endPoint: .bottom
    )
  }
}

private struct StaggeredEntrance: ViewModifier {
  var index: Int
  var appeared: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func body(content: Content) -> some View {
    content
      .opacity(appeared || reduceMotion ? 1 : 0)
      .offset(y: appeared || reduceMotion ? 0 : 14)
      .animation(
        reduceMotion
          ? .easeOut(duration: 0.15)
          : .spring(response: 0.5, dampingFraction: 0.88)
            .delay(Double(index) * 0.055),
        value: appeared
      )
  }
}

/// Press feedback: a small, springy scale-down. Interruptible by
/// construction because it tracks the button's pressed state.
struct PressableButtonStyle: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(
        configuration.isPressed && !reduceMotion ? 0.97 : 1
      )
      .opacity(configuration.isPressed ? 0.88 : 1)
      .animation(
        Design.snappySpring(reduceMotion: reduceMotion),
        value: configuration.isPressed)
  }
}

struct SectionTitle: View {
  var title: String
  var systemImage: String

  var body: some View {
    Label(title, systemImage: systemImage)
      .font(.system(.headline, design: .serif))
      .accessibilityAddTraits(.isHeader)
  }
}

struct StatusPill: View {
  var label: String
  var tint: Color = .accentColor

  var body: some View {
    Text(label)
      .font(.caption.weight(.semibold))
      .lineLimit(1)
      .padding(.horizontal, 10)
      .padding(.vertical, 5)
      .background(tint.opacity(0.14), in: Capsule())
      .foregroundStyle(tint)
  }
}

struct MetricView: View {
  var title: String
  var value: String
  var tint: Color = .primary

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(title)
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
      Text(value)
        .font(.title3.weight(.semibold).monospacedDigit())
        .foregroundStyle(tint)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .contentTransition(.numericText())
    }
    .frame(
      maxWidth: .infinity, maxHeight: .infinity,
      alignment: .topLeading
    )
    .padding(14)
    .background(
      .thinMaterial,
      in: RoundedRectangle(cornerRadius: 18, style: .continuous)
    )
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(title) \(value)")
  }
}

struct StatRow: View {
  var title: String
  var value: String

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Text(title)
        .foregroundStyle(.secondary)
      Spacer(minLength: 8)
      Text(value)
        .fontWeight(.medium)
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .contentTransition(.numericText())
    }
    .font(.subheadline)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(title) \(value)")
  }
}

/// Four-segment fuel gauge, matching the web header. Segments fill
/// with a spring whenever the level changes.
struct SegmentedFuelBar: View {
  var progress: Double
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 4) {
      ForEach(0..<4, id: \.self) { index in
        let segment = min(max(progress * 4 - Double(index), 0), 1)
        GeometryReader { proxy in
          ZStack(alignment: .leading) {
            Capsule().fill(.primary.opacity(0.12))
            Capsule()
              .fill(
                progress < 0.18
                  ? Color.orange : Color.accentColor
              )
              .frame(width: proxy.size.width * segment)
          }
        }
        .frame(height: 6)
      }
    }
    .animation(
      Design.spring(reduceMotion: reduceMotion), value: progress
    )
    .accessibilityElement()
    .accessibilityLabel("油箱剩余")
    .accessibilityValue("\(Int((progress * 100).rounded()))%")
  }
}

struct EmptyStateView: View {
  var systemImage: String
  var title: String
  var message: String?

  var body: some View {
    VStack(spacing: 10) {
      Image(systemName: systemImage)
        .font(.title)
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      Text(title)
        .font(.headline)
      if let message {
        Text(message)
          .font(.subheadline)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 32)
    .padding(.horizontal, 20)
    .cardSurface()
    .accessibilityElement(children: .combine)
  }
}

/// Labelled numeric/text field with a material surface and a focus ring.
struct JournalField: View {
  var label: String
  @Binding var text: String
  var placeholder: String = ""
  var suffix: String?
  var meta: String?
  var keyboard: UIKeyboardType = .decimalPad
  var accessibilityHint: String?

  @FocusState private var isFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(alignment: .firstTextBaseline) {
        Text(label)
          .font(.subheadline.weight(.medium))
        Spacer()
        if let meta {
          Text(meta)
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
      }
      HStack(spacing: 8) {
        TextField(placeholder, text: $text)
          .keyboardType(keyboard)
          .font(.system(keyboard == .decimalPad ? .title3 : .body, design: .serif).monospacedDigit())
          .focused($isFocused)
          .submitLabel(.done)
          .accessibilityLabel(label)
          .accessibilityHint(accessibilityHint ?? "")
        if let suffix {
          Text(suffix)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
      }
      .padding(.horizontal, 14)
      .frame(minHeight: 50)
      .background(
        .thinMaterial,
        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
      )
      .overlay {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
          .strokeBorder(
            isFocused
              ? Color.accentColor.opacity(0.65)
              : Color.primary.opacity(0.06),
            lineWidth: isFocused ? 1.5 : 1)
      }
      .animation(
        Design.snappySpring(reduceMotion: reduceMotion),
        value: isFocused)
    }
  }
}

/// Top toast, Liquid Glass, springs in and can be tapped away.
struct NoticeToast: View {
  var message: String
  var onDismiss: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Button(action: onDismiss) {
      HStack(spacing: 12) {
        Image(systemName: "car.side.fill")
          .font(.title3)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 1) {
          Text("Way Journal")
            .font(.subheadline.weight(.semibold))
          Text(message)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
        }
        Spacer(minLength: 4)
        Image(systemName: "xmark")
          .font(.caption.weight(.bold))
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 12)
      .frame(maxWidth: 520)
      .glassEffect(
        .regular.interactive(),
        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
    .buttonStyle(PressableButtonStyle())
    .padding(.horizontal, 16)
    .transition(
      reduceMotion
        ? .opacity
        : .move(edge: .top).combined(with: .opacity)
    )
    .accessibilityLabel("通知：\(message)")
    .accessibilityHint("点按关闭")
  }
}

struct WarningBanner: View {
  var message: String
  var isError: Bool

  var body: some View {
    Label(
      message,
      systemImage: isError ? "exclamationmark.circle.fill" : "exclamationmark.triangle.fill"
    )
    .font(.subheadline)
    .foregroundStyle(isError ? Color.red : Color.orange)
    .padding(.horizontal, 14)
    .padding(.vertical, 11)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      (isError ? Color.red : Color.orange).opacity(0.12),
      in: RoundedRectangle(cornerRadius: 16, style: .continuous)
    )
    .accessibilityElement(children: .combine)
  }
}

extension Color {
  static let journalInk = Color(red: 0.045, green: 0.17, blue: 0.155)
}

struct RoadArtwork: View {
  let scene: RoadScene

  var body: some View {
    GeometryReader { proxy in
      // Preserve the print's proportions. On a wide screen, anchor the
      // horizon in the middle and clear the sky behind the range label.
      let wide = proxy.size.width > proxy.size.height * 0.65
      Image(scene.rawValue)
        .resizable()
        .scaledToFill()
        .frame(width: proxy.size.width, height: proxy.size.height)
        .clipped()
        .allowsHitTesting(false)
        .overlay {
          if wide {
            let sky = scene.isNight ? Color.black : Color(red: 1, green: 0.96, blue: 0.85)
            LinearGradient(colors: [sky.opacity(0.92), sky.opacity(0.6), .clear],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
          }
        }
        .accessibilityHidden(true)
    }
  }
}

struct VehicleSignature: View {
  let name: String
  let size: CGFloat
  var body: some View {
    let latin = name.unicodeScalars.allSatisfy { $0.isASCII }
    Text(verbatim: name)
      .font(latin
        ? .custom("Baskerville-SemiBoldItalic", size: size, relativeTo: .title)
        : .system(size: size * 0.88, weight: .medium, design: .serif))
      .tracking(latin ? 0.15 : 0.6)
      .multilineTextAlignment(.center)
      .lineLimit(2)
      .minimumScaleFactor(0.58)
      .allowsTightening(true)
      .padding(.horizontal, 2)
      .accessibilityLabel(name)
  }
}

/// Anchors a scaled-to-fill header image at 75% of its height, so the
/// crop keeps the lower part of the artwork in view.
private struct FocalThreeQuartersAlignment: AlignmentID {
  static func defaultValue(in context: ViewDimensions) -> CGFloat {
    context.height * 0.75
  }
}

extension VerticalAlignment {
  static let focalThreeQuarters = VerticalAlignment(FocalThreeQuartersAlignment.self)
}

extension View {
  func page() -> some View {
    self.padding(20)
      .frame(maxWidth: .infinity, alignment: .leading)
      .foregroundStyle(Color.journalInk)
      .background(PaperStock())
      .clipShape(TornPaper())
      .shadow(color: .black.opacity(0.09), radius: 5, y: 3)
      .environment(\.colorScheme, .light)
  }
}

struct SceneStrip: View {
  let scene: RoadScene

  var body: some View {
    GeometryReader { geo in
      Image(scene.rawValue).resizable().scaledToFill()
        .frame(width: geo.size.width, height: geo.size.height,
               alignment: Alignment(horizontal: .center, vertical: .focalThreeQuarters))
        .clipped().allowsHitTesting(false).accessibilityHidden(true)
    }
  }
}

struct JournalCover: View {
  let scene: RoadScene
  let title: String
  let chapter: String
  let detail: String

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("WAY JOURNAL    /    " + chapter).font(.caption.monospaced().bold())
      VehicleSignature(name: title, size: 33)
      Text(detail).font(.footnote.monospacedDigit())
    }
    .padding(20)
    .frame(maxWidth: .infinity, minHeight: 136, alignment: .leading)
    .foregroundStyle(.white)
    .background {
      SceneStrip(scene: scene)
        .overlay(LinearGradient(colors: [.black.opacity(0.78), .black.opacity(0.12)],
                                startPoint: .leading, endPoint: .trailing))
    }
    .clipShape(RoundedRectangle(cornerRadius: 22))
  }
}

// The bar floats over the tab host. Reserve its measured footprint inside
// each tab so a full-bleed wallpaper can continue behind the glass.
extension EnvironmentValues {
  @Entry var journalBottomClearance: CGFloat = 0
}
