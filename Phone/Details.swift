import EventKit
import EventKitUI
import SwiftUI

struct Lines: View {
  let title: String
  let lines: [String]
  var body: some View {
    if !lines.isEmpty {
      Section(title) { ForEach(lines.indices, id: \.self) { Text(lines[$0]).monospacedDigit() } }
    }
  }
}
struct Details: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  let id: String
  @State var calendar = false
  @State var delete = false
  func form(_ item: Item) -> [String] {
    s.library.games.reversed().filter {
      $0.id != id && $0.phase == .final && $0.ids.contains(item.id) && !s.p.hidden($0)
        && $0.start < (s.library.records[id]?.start ?? Date())
    }.prefix(5).map { m in
      m.title + " · " + [m.home, m.away].compactMap { $0 }.joined(separator: " – ")
    }
  }

  private func dateLine(_ m: Match) -> String {
    let clock = m.tbc ? "TBC" : s.p.time(m.start) + " " + s.p.tz.identifier
    return s.p.day(m.start) + " · " + clock
  }
  private func summary(_ m: Match) -> some View {
    Section {
      Text(m.title).font(.title2.bold())

      Text(dateLine(m)).monospacedDigit()
      if !m.venue.isEmpty { Label(m.venue, systemImage: "mappin.and.ellipse") }
      if !m.stage.isEmpty { Text(m.stage).font(.subheadline) }
      if m.upcoming(Date(), s.p.calendar) && !m.tbc {
        Text(m.start, style: .relative).foregroundStyle(.secondary)
      }
      if m.phase != .scheduled { Text(m.status(Date(), s.p)) }
      if s.p.hidden(m) {
        Button("Reveal match") { s.change { $0.revealed.insert(id) } }
      } else if let a = m.home, let b = m.away {
        Text(a + "  –  " + b).font(.title.monospacedDigit().bold())
      }
      Text("Updated " + s.p.format(m.updated, "d MMM HH:mm")).font(.caption).foregroundStyle(
        .secondary)
    } header: {
      Text(m.league.name)
    }

  }
  @ViewBuilder private func reports(_ m: Match) -> some View {
    if !s.p.hidden(m) {
      Lines(title: "Innings", lines: m.innings.map { $0.label + " · " + $0.score })
      Lines(title: "Timeline", lines: m.timeline)
      Lines(title: "Lineups", lines: m.lineup)
      if !s.p.spoiler { Lines(title: "Standings", lines: m.table) }
      Lines(title: m.a.name + " form", lines: form(m.a))
      Lines(title: m.b.name + " form", lines: form(m.b))
    }

  }
  private func actions(_ m: Match) -> some View {
    let sharedText = m.title + " · " + dateLine(m)
    let saveLabel = s.p.saved.contains(id) ? "Remove from saved" : "Save match"
    return Section {
      Button {
        s.change { prefs in
          if !prefs.saved.insert(id).inserted { prefs.saved.remove(id) }
        }
      } label: {
        Label(saveLabel, systemImage: "bookmark")
      }
      ShareLink(item: sharedText)
      if !m.tbc && m.phase == .scheduled {
        Button("Add to Calendar", systemImage: "calendar.badge.plus") { calendar = true }
      }
      #if FULL
        if s.p.activities && !m.phase.finished && m.phase != .postponed {
          Button(s.tracks(m) ? "Stop tracking" : "Track session on Lock Screen") { s.track(m) }
          Text("Updates require fresh data. Restart tracking for another session after expiry.")
            .font(.caption)
        }
      #endif
    }

  }
  private func controls(_ m: Match) -> some View {
    Section {
      ForEach([m.a, m.b, m.league]) { item in
        HStack {
          Text(item.name)
          Spacer()
          FollowButton(item: item)
        }
      }
      Button(s.p.excluded.contains(id) ? "Restore fixture" : "Exclude from For You") {
        s.change { if !$0.excluded.insert(id).inserted { $0.excluded.remove(id) } }
      }
      if m.manual { Button("Delete local fixture", role: .destructive) { delete = true } }
    }

  }
  var body: some View {
    if let m = s.library.records[id] {
      List {

        summary(m)
        reports(m)
        actions(m)
        Offset(scope: id)
        controls(m)
      }.navigationTitle("Match").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $calendar) { CalendarEditor(match: m) }
        .confirmationDialog("Delete fixture?", isPresented: $delete) {
          Button("Delete", role: .destructive) {
            s.library.records.removeValue(forKey: id)
            s.commit()
            dismiss()
          }
        }
        .task(id: id) { await s.enrich(m) }
    } else {
      ContentUnavailableView("Fixture unavailable", systemImage: "calendar.badge.exclamationmark")
    }
  }
}
struct CalendarEditor: UIViewControllerRepresentable {
  let match: Match
  @Environment(\.dismiss) var dismiss
  class Coordinator: NSObject, EKEventEditViewDelegate {
    let close: () -> Void
    init(_ close: @escaping () -> Void) { self.close = close }
    func eventEditViewController(
      _ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction
    ) { close() }
  }
  func makeCoordinator() -> Coordinator { Coordinator { dismiss() } }
  func makeUIViewController(context: Context) -> EKEventEditViewController {
    let vc = EKEventEditViewController()
    let store = EKEventStore()
    let event = EKEvent(eventStore: store)
    event.title = match.title
    event.startDate = match.start
    event.endDate = match.start.addingTimeInterval(3600)
    event.location = match.venue
    vc.eventStore = store
    vc.event = event
    vc.editViewDelegate = context.coordinator
    return vc
  }
  func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}
}
