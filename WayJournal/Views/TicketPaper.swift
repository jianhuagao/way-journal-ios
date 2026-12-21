import SwiftUI

/// The same paper is used on screen and by ImageRenderer. No screen chrome
/// or user wallpaper is ever baked into the exported picture.
struct TicketPaper: View {
  let ticket: TravelReceipt
  let stamped: Bool
  let includeNote: Bool

  private var trip: TripRecord { ticket.last }
  private var stats: TripStats { ticket.stats }
  private let ink = Color(red: 0.09, green: 0.12, blue: 0.10)

  var body: some View {
    VStack(spacing: 10) {
      VStack(spacing: 3) {
        VehicleSignature(name: ticket.vehicleName, size: 35)
        Text(ticket.title).tracking(5).font(.system(.subheadline, design: .serif))
      }
      rule
      engraving
      if ticket.edition == .trip {
        row(Format.dateOnly(isoString: trip.date).replacingOccurrences(of: "-", with: "."),
            Format.timeOnly(isoString: trip.date))
        Text(odometer(trip.odometer - trip.distance) + "  →  " + odometer(trip.odometer) + " km")
          .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        row(ticket.serial, "\(stats.count) 次行驶")
      }
      rule
      row("行驶里程", Format.kilometers(stats.distance))
      row("消耗燃油", Format.fuel(stats.fuelUsed))
      row("平均油耗", Format.fuelConsumption(stats.averageConsumption))
      if ticket.edition == .trip {
        row("用油单价", Format.fuelPrice(trip.pricePerLiterUsed))
      } else {
        row("每公里成本", Format.costPerKm(stats.costPerKm))
      }
      if !ticket.highlights.isEmpty {
        rule
        ForEach(ticket.highlights.indices, id: \.self) { index in
          let pair = ticket.highlights[index]
          row(pair.0, pair.1)
        }
      }
      if includeNote && ticket.edition == .trip && !trip.note.isEmpty {
        rule
        Text(String(trip.note.prefix(240)) + (trip.note.count > 240 ? "…" : ""))
          .font(.system(.footnote, design: .serif))
          .lineLimit(8)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      rule
      HStack(alignment: .firstTextBaseline) {
        Text("估算油费").font(.system(.headline, design: .serif))
        Spacer(minLength: 4)
        Text(Format.money(stats.cost))
          .font(.custom("Baskerville-Bold", size: 34, relativeTo: .largeTitle))
          .lineLimit(1).minimumScaleFactor(0.55)
      }
      rule
      VStack(spacing: 5) {
        barcode
        Text("NO. " + ticket.serial).font(.caption.monospaced()).tracking(2)
      }
    }
    .font(.system(.subheadline, design: .monospaced).weight(.medium))
    .foregroundStyle(ink)
    .padding(.horizontal, 21)
    .padding(.vertical, 25)
    .background { PaperStock() }
    .clipShape(TornPaper())
    .environment(\.colorScheme, .light)
  }

  private func odometer(_ value: Double) -> String {
    value.formatted(.number.locale(Locale(identifier: "en_US")).precision(.fractionLength(0...2)))
  }

  private func row(_ title: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Text(title).fontDesign(.serif)
      Spacer(minLength: 0)
      Text(value).multilineTextAlignment(.trailing)
    }
    .accessibilityElement(children: .combine)
  }

  private var rule: some View {
    Path { path in
      path.move(to: .zero)
      path.addLine(to: CGPoint(x: 1000, y: 0))
    }
    .stroke(ink.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
    .frame(maxWidth: .infinity).frame(height: 1).clipped()
    .accessibilityHidden(true)
  }

  private var engraving: some View {
    GeometryReader { geo in
      if ticket.scene == .coast {
        Image("Etching").resizable().scaledToFill()
          .frame(width: geo.size.width, height: geo.size.height)
          .clipped().blendMode(.multiply)
      } else {
        Image(ticket.scene.rawValue).resizable()
          .frame(width: geo.size.width, height: geo.size.height * 3.6)
          .offset(y: -geo.size.height * 1.85)
          .saturation(0.68)
      }
    }
    .frame(height: 108)
    .clipped()
    .overlay(alignment: .bottomTrailing) {
      Postmark(ticket: ticket)
        .offset(x: -12, y: 6)
        .rotationEffect(.degrees(-9))
        .scaleEffect(stamped ? 1 : 1.7)
        .opacity(stamped ? 1 : 0)
    }
    .padding(.bottom, 6)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(ticket.caption)
  }

  // A decorative print pattern, intentionally free of trip IDs and notes.
  private var barcode: some View {
    let serial = ticket.serial
    return Canvas { context, size in
      var x = CGFloat.zero
      var seed = serial.utf8.reduce(19) { ($0 * 31 + Int($1)) % 65521 }
      while x < size.width - 3 {
        seed = (seed * 137 + 47) % 65521
        let width = CGFloat(1 + seed % 3)
        context.fill(Path(CGRect(x: x, y: 0, width: width, height: size.height)),
                     with: .color(.black))
        x += width + CGFloat(1 + seed % 2)
      }
    }
    .frame(width: 132, height: 23)
    .accessibilityHidden(true)
  }
}

struct PaperStock: View {
  var body: some View {
    LinearGradient(colors: [
      Color(red: 0.94, green: 0.885, blue: 0.77),
      Color(red: 1, green: 0.978, blue: 0.91),
      Color(red: 0.986, green: 0.95, blue: 0.87),
      Color(red: 1, green: 0.976, blue: 0.91)
    ], startPoint: .topLeading, endPoint: .bottomTrailing)
    .overlay {
      Canvas { context, size in
        var state: UInt64 = 1681
        func next() -> CGFloat {
          state = state &* 6364136223846793005 &+ 1
          return CGFloat(state >> 32) / 4294967296
        }
        var fibers = Path()
        for _ in 0..<Int(size.width * size.height / 9) {
          let p = CGPoint(x: size.width * next(), y: size.height * next())
          fibers.move(to: p)
          fibers.addLine(to: CGPoint(x: p.x + next() * 2, y: p.y + next() - 0.5))
        }
        context.stroke(fibers, with: .color(.brown.opacity(0.22)), lineWidth: 0.4)
      }
    }
    .overlay(alignment: .bottom) {
      LinearGradient(colors: [.clear, .brown.opacity(0.07), .white.opacity(0.35)],
                     startPoint: .top, endPoint: .bottom).frame(height: 25)
    }
  }
}

struct TornPaper: Shape {
  func path(in rect: CGRect) -> Path {
    let count = max(1, Int(rect.width / 7))
    let step = rect.width / CGFloat(count)
    var path = Path()
    path.move(to: .zero)
    for i in 0..<count {
      let x = CGFloat(i) * step
      path.addLine(to: CGPoint(x: x + step / 2, y: 3.4 + 0.6 * sin(x)))
      path.addLine(to: CGPoint(x: x + step, y: 0))
    }
    for i in (1...count).reversed() {
      let x = CGFloat(i) * step
      path.addLine(to: CGPoint(x: x, y: rect.height))
      path.addLine(to: CGPoint(x: x - step / 2, y: rect.height - 3.7 + cos(x)))
    }
    path.addLine(to: CGPoint(x: 0, y: rect.height))
    path.closeSubpath()
    return path
  }
}

private struct Postmark: View {
  let ticket: TravelReceipt
  private var symbol: String {
    switch ticket.stamp {
    case .best: return "leaf"
    case .milestone: return "flag.checkered"
    case .monthly: return "calendar"
    case .annual: return "sparkles"
    case .scenic:
      switch ticket.scene {
      case .coast: return "sun.horizon"
      case .dawn: return "sunrise"
      case .pass: return "mountain.2"
      case .moon: return "moon.stars"
      case .sakura: return "camera.macro"
      case .bamboo: return "leaf"
      case .lavender: return "sun.max"
      case .dunes: return "sunset"
      case .snow: return "snowflake"
      case .aurora: return "sparkles"
      }
    }
  }

  var body: some View {
    VStack(spacing: 2) {
      Image(systemName: symbol).font(.system(size: 19, weight: .medium))
      Text(ticket.caption).font(.system(size: 8, weight: .bold, design: .serif))
    }
    .frame(width: 58, height: 58)
    .overlay(alignment: .trailing) {
      Path { path in
        for line in 0..<4 {
          let y = CGFloat(line * 5 + 20)
          path.move(to: CGPoint(x: 57, y: y))
          path.addCurve(to: CGPoint(x: 98, y: y), control1: CGPoint(x: 72, y: y - 9),
                        control2: CGPoint(x: 80, y: y + 8))
        }
      }.stroke(lineWidth: 1.2)
    }
    .overlay(Circle().stroke(style: StrokeStyle(lineWidth: 1.6, dash: [58, 1, 12, 0.7])))
    .overlay(Circle().inset(by: 4).stroke(lineWidth: 0.7))
    .background(Color(red: 1, green: 0.96, blue: 0.85).opacity(0.94), in: Circle())
    .foregroundStyle(ticket.stamp == .best ? Color(red: 0.04, green: 0.4, blue: 0.26) :
      Color(red: 0.78, green: 0.22, blue: 0.09))
  }
}
