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
        Text("Way Journal")
          .font(.custom("Baskerville-Italic", size: 35, relativeTo: .largeTitle))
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
    .background {
      Color(red: 1.0, green: 0.975, blue: 0.91)
        .overlay {
          GeometryReader { geo in
            // The empty sky of the print supplies a continuous paper grain.
            Image("Coast").resizable()
              .frame(width: geo.size.width, height: geo.size.height * 2.7)
              .saturation(0.3).opacity(0.32)
          }.clipped()
        }
    }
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
        .offset(x: 9, y: 6)
        .rotationEffect(.degrees(-12))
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

private struct TornPaper: Shape {
  func path(in rect: CGRect) -> Path {
    let count = max(1, Int(rect.width / 9))
    let step = rect.width / CGFloat(count)
    var path = Path()
    path.move(to: .zero)
    for i in 0..<count {
      let x = CGFloat(i) * step
      path.addLine(to: CGPoint(x: x + step / 2, y: 4))
      path.addLine(to: CGPoint(x: x + step, y: 0))
    }
    for i in (1...count).reversed() {
      let x = CGFloat(i) * step
      path.addLine(to: CGPoint(x: x, y: rect.height))
      path.addLine(to: CGPoint(x: x - step / 2, y: rect.height - 4))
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
      }
    }
  }

  var body: some View {
    VStack(spacing: 2) {
      Image(systemName: symbol).font(.system(size: 19, weight: .medium))
      Text(ticket.caption).font(.system(size: 8, weight: .bold, design: .serif))
    }
    .frame(width: 58, height: 58)
    .overlay(Circle().stroke(lineWidth: 1.6))
    .overlay(Circle().inset(by: 4).stroke(lineWidth: 0.7))
    .background(Color(red: 1, green: 0.96, blue: 0.85).opacity(0.94), in: Circle())
    .foregroundStyle(ticket.stamp == .best ? Color(red: 0.04, green: 0.4, blue: 0.26) :
      Color(red: 0.78, green: 0.22, blue: 0.09))
  }
}
