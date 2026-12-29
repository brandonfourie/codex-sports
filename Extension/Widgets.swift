import ActivityKit
import SwiftUI
import WidgetKit

struct AgendaEntry: TimelineEntry {
  let date: Date
  var cards: [Card]
}
struct AgendaProvider: TimelineProvider {
  let mode: Int
  func placeholder(in context: Context) -> AgendaEntry { .init(date: Date(), cards: []) }
  func getSnapshot(in context: Context, completion: @escaping (AgendaEntry) -> Void) {
    completion(entry(Date()))
  }
  func entry(_ date: Date) -> AgendaEntry {
    guard let url = Snapshot.url, let data = try? Data(contentsOf: url),
      let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
      snapshot.lists.indices.contains(mode)
    else { return AgendaEntry(date: date, cards: []) }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: snapshot.zone) ?? .current
    return AgendaEntry(
      date: date,
      cards: snapshot.lists[mode].filter { m in
        if mode == 1 {
          return cal.isDate(m.start, inSameDayAs: date)
            || (m.live && date.timeIntervalSince(m.stamp) < 900)
        }
        if mode == 0 {
          return m.start >= date || (m.live && date.timeIntervalSince(m.stamp) < 900)
            || m.detail.contains("TBC") && cal.isDate(m.start, inSameDayAs: date)
        }
        return true
      })
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<AgendaEntry>) -> Void) {
    let now = Date()
    let entries = (0...8).map { entry(now.addingTimeInterval(Double($0) * 900)) }
    completion(Timeline(entries: entries, policy: .atEnd))
  }
}
struct NextWidget: Widget {
  var body: some WidgetConfiguration { agenda(mode: 0, name: "Next match") }
}
struct TodayWidget: Widget {
  var body: some WidgetConfiguration { agenda(mode: 1, name: "Today") }
}
struct ScoresWidget: Widget {
  var body: some WidgetConfiguration { agenda(mode: 2, name: "Scores") }
}
@MainActor private func agenda(mode: Int, name: String) -> some WidgetConfiguration {
  StaticConfiguration(kind: "matchday.\(mode)", provider: AgendaProvider(mode: mode)) { entry in
    AgendaView(entry: entry, name: name).containerBackground(.background, for: .widget)
  }.configurationDisplayName(name).description("From your follows").supportedFamilies([
    .systemSmall, .systemMedium, .systemLarge,
  ])
}
struct AgendaView: View {
  @Environment(\.widgetFamily) var family
  let entry: AgendaEntry
  let name: String
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Label(name, systemImage: "calendar").font(.caption.bold()).foregroundStyle(.green)
      if entry.cards.isEmpty { Text("No fixtures cached").font(.subheadline) }
      ForEach(entry.cards.prefix(family == .systemSmall ? 1 : family == .systemMedium ? 2 : 4)) {
        m in
        Link(destination: m.link) {
          VStack(alignment: .leading, spacing: 2) {
            Text(m.home + " v " + m.away).font(.subheadline.bold()).lineLimit(2)
            if !m.score.isEmpty { Text(m.score).monospacedDigit().bold() }
            if m.live && entry.date.timeIntervalSince(m.stamp) > 900 {
              Text("Last report").foregroundStyle(.secondary)
            } else {
              Text(m.detail).foregroundStyle(.secondary).lineLimit(1)
            }
          }.font(.caption)
        }
      }
      Spacer(minLength: 0)
    }.frame(maxWidth: .infinity, alignment: .leading).widgetURL(entry.cards.first?.link)
  }
}
struct LockPanel: View {
  var card: Card
  var stale: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(card.home + " v " + card.away).bold()
      if !card.score.isEmpty { Text(card.score).font(.title3.monospacedDigit()) }
      HStack {
        Text(stale ? "Last report" : card.detail).lineLimit(1)
        Spacer()
        Text(card.stamp, style: .relative)
      }.font(.caption)
    }.padding().widgetURL(card.link)
  }
}
struct LiveWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: Tracking.self) { context in
      LockPanel(card: context.state.card, stale: context.isStale)
    } dynamicIsland: { context in
      let card = context.state.card
      return DynamicIsland {
        DynamicIslandExpandedRegion(.center) { LockPanel(card: card, stale: context.isStale) }
      } compactLeading: {
        Text(String(card.home.prefix(3)))
      } compactTrailing: {
        Text(
          context.isStale ? "Old" : card.score.isEmpty ? String(card.away.prefix(3)) : card.score
        ).lineLimit(1)
      } minimal: {
        Image(systemName: context.isStale ? "clock" : "sportscourt")
      }
      .widgetURL(card.link)
    }
  }
}
@main struct MatchdayWidgets: WidgetBundle {
  var body: some Widget {
    NextWidget()
    TodayWidget()
    ScoresWidget()
    LiveWidget()
  }
}
