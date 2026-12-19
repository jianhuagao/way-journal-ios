import SwiftUI

struct ReceiptAlbum: View {
  @Environment(JournalStore.self) private var journal
  @Environment(\.dismiss) private var dismiss
  @State private var selection: TravelReceipt.Edition = .trip
  @State private var selected: TravelReceipt?

  var body: some View {
    let book = TicketBook(data: journal.data)
    NavigationStack {
      VStack(spacing: 8) {
        Picker("票夹", selection: $selection) {
          Text("行程小票").tag(TravelReceipt.Edition.trip)
          Text("月度长票").tag(TravelReceipt.Edition.month)
          Text("年度纪念册").tag(TravelReceipt.Edition.year)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        if book.trips.isEmpty {
          ContentUnavailableView("还没有小票", systemImage: "ticket",
            description: Text("记录第一次行驶后，这里会自动收好你的旅程。"))
        } else {
          ScrollView {
            LazyVStack(spacing: 15) {
              Text(journal.data.settings.carName + " · " + "仅统计已记录的行驶")
                .font(.footnote).backgroundText()
              ForEach(selection == .trip ? book.trips : selection == .month ? book.months : book.years) { ticket in
                Button { selected = ticket } label: {
                  stub(ticket)
                }
                .buttonStyle(PressableButtonStyle())
              }
            }
            .frame(maxWidth: 610)
            .padding()
            .frame(maxWidth: .infinity)
          }
        }
      }
      .navigationTitle("行程票夹")
      .journalBackground()
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("完成") { dismiss() }
        }
      }
      .fullScreenCover(item: $selected) { ReceiptView(ticket: $0) }
    }
  }

  private func stub(_ ticket: TravelReceipt) -> some View {
    HStack(spacing: 14) {
      Image(ticket.scene.rawValue)
        .resizable().scaledToFill()
        .frame(width: 70, height: 90, alignment: .bottom)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 6) {
        Text(ticket.edition == .trip ? Format.dateTime(isoString: ticket.last.date) : ticket.serial)
          .font(.caption.monospacedDigit())
        Text(Format.money(ticket.stats.cost))
          .font(.system(.title2, design: .serif, weight: .semibold))
        Text(ticket.caption + " · " + Format.kilometers(ticket.stats.distance))
          .font(.footnote)
      }
      .multilineTextAlignment(.leading)
      Spacer(minLength: 0)
      Image(systemName: "chevron.right").font(.footnote.weight(.bold))
    }
    .foregroundStyle(Color.journalInk)
    .padding(12)
    .background(Color(red: 1, green: 0.97, blue: 0.9), in: RoundedRectangle(cornerRadius: 17))
    .accessibilityElement(children: .combine)
  }
}
