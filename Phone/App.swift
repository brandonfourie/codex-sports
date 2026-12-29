import SwiftUI

@main struct MatchdayApp: App {
  @UIApplicationDelegateAdaptor(Delegate.self) var delegate
  @StateObject var store = Store.shared
  @Environment(\.scenePhase) var phase
  var body: some Scene {
    WindowGroup {
      Root().environmentObject(store).tint(.emerald)
        .preferredColorScheme(store.p.theme == 1 ? .light : store.p.theme == 2 ? .dark : nil)
        .onOpenURL { if let id = Match.route($0) { store.detail = id } }
        .task(id: phase) {
          if phase == .active {
            #if FULL
              store.publish()
            #endif
            await store.permissions()
            await store.refresh()
            while !Task.isCancelled {
              do { try await Task.sleep(for: .seconds(120)) } catch { return }
              if store.p.poll && !ProcessInfo.processInfo.isLowPowerModeEnabled {
                await store.refresh(live: true)
              }
            }
          } else if phase == .background {
            store.scheduleBackground()
          }
        }
    }
  }
}
extension Color {
  static let emerald = Color(
    UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.24, green: 0.86, blue: 0.65, alpha: 1)
        : UIColor(red: 0, green: 0.46, blue: 0.32, alpha: 1)
    })
}
struct Root: View {
  @EnvironmentObject var s: Store
  @State var setup = false
  @State var settings = false
  static let tabs = ["For You", "Recommended", "Explore", "Following"]
  let icons = ["calendar.day.timeline.left", "sparkles", "magnifyingglass", "star"]
  var body: some View {
    TabView(selection: $s.tab) {
      ForEach(0..<4, id: \.self) { index in
        NavigationStack {
          Group {
            switch index {
            case 0: Agenda(setup: $setup)
            case 1: Recommendations()
            case 2: Explore()
            default: Following()
            }
          }.navigationTitle(Self.tabs[index]).navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { settings = true }
              }
            }
            .navigationDestination(for: Item.self) { Profile(item: $0) }
            .refreshable { await s.refresh(force: true) }
        }.tabItem { Label(Self.tabs[index], systemImage: icons[index]) }.tag(index)
      }
    }
    .task { setup = !s.p.onboarded && s.detail == nil }
    .sheet(isPresented: $settings) { NavigationStack { SettingsView().toolbar { Done() } } }
    .sheet(isPresented: $setup) { PickerFlow().interactiveDismissDisabled() }
    .sheet(isPresented: Binding(get: { s.detail != nil }, set: { if !$0 { s.detail = nil } })) {
      NavigationStack {
        if let id = s.detail { Details(id: id).toolbar { Done() } }
      }
    }
    .onChange(of: s.detail) { _, id in
      if id != nil {
        setup = false
        settings = false
      }
    }
    .alert(
      "Matchday",
      isPresented: Binding(get: { s.message != nil }, set: { if !$0 { s.message = nil } })
    ) {
      Button("OK") { s.message = nil }
    } message: {
      Text(s.message ?? "")
    }
  }
}
struct Done: ToolbarContent {
  @Environment(\.dismiss) var dismiss
  var body: some ToolbarContent {
    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
  }
}
struct Crest: View {
  let item: Item
  @ScaledMetric var size: CGFloat = 30
  var body: some View {
    let letters = item.name.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init)
      .joined()
    ZStack {
      Image(systemName: item.league ? "trophy.fill" : "shield.fill").resizable().scaledToFit()
        .foregroundStyle(Color.emerald.opacity(item.league ? 0.9 : 0.14))
      if !item.league { Text(letters).font(.caption2.bold()).foregroundStyle(Color.emerald) }
    }.frame(width: size, height: size).accessibilityHidden(true)
  }
}
struct FixtureRow: View {
  @EnvironmentObject var s: Store
  @Environment(\.dynamicTypeSize) var size
  let m: Match
  var next = false
  @State var alert = false
  func line(_ item: Item, _ score: String?) -> some View {
    HStack {
      if s.p.crests { Crest(item: item) }
      Text(item.name).font(next ? .headline : .body).fontWeight(.medium)
      Spacer(minLength: 4)
      if !s.p.hidden(m), let score { Text(score).font(.headline.monospacedDigit()) }
    }
  }
  var body: some View {
    HStack(spacing: 4) {
      Button {
        s.detail = m.id
      } label: {
        VStack(alignment: .leading, spacing: s.p.compact ? 2 : 6) {
          if next {
            Label("Up next", systemImage: "arrow.forward.circle.fill").font(.caption.bold())
              .foregroundStyle(Color.emerald)
          }
          let layout =
            size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
          layout {
            VStack(spacing: s.p.compact ? 2 : 6) {
              line(m.a, m.home)
              line(m.b, m.away)
            }
            Text(m.status(Date(), s.p)).font(.subheadline.monospacedDigit().weight(.semibold))
              .lineLimit(3).frame(
                maxWidth: size.isAccessibilitySize ? .infinity : 106, alignment: .trailing
              ).foregroundStyle(m.phase.running && !m.stale(Date()) ? Color.emerald : .secondary)
          }
        }.contentShape(Rectangle()).accessibilityElement(children: .combine)
      }.buttonStyle(.plain)
      Button {
        alert = true
      } label: {
        Image(systemName: s.p.minutes(m) >= 0 ? "bell.fill" : "bell").frame(width: 44, height: 44)
      }.buttonStyle(.borderless).accessibilityLabel("Reminder for " + m.title)
    }.padding(.vertical, s.p.compact ? 0 : 5)
      .sheet(isPresented: $alert) {
        NavigationStack {
          Form { Offset(scope: m.id) }.navigationTitle("Match reminder").toolbar { Done() }
        }.presentationDetents([.medium, .large])
      }
  }
}
struct GameList: View {
  @EnvironmentObject var s: Store
  let games: [Match]
  var next: String? = nil
  var body: some View {
    let groups = Dictionary(grouping: games) { s.p.calendar.startOfDay(for: $0.start) }
    ForEach(groups.keys.sorted(), id: \.self) { date in
      Section {
        let day = groups[date] ?? []
        ForEach(Array(day.enumerated()), id: \.element.id) { i, m in
          VStack(alignment: .leading) {
            if i == 0 || day[i - 1].league.id != m.league.id {
              Text(m.league.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            FixtureRow(m: m, next: m.id == next)
          }.listRowBackground(
            m.id == next
              ? Color.emerald.opacity(0.09) : Color(uiColor: .secondarySystemGroupedBackground))
        }
      } header: {
        Text(s.p.day(date)).font(.subheadline.bold()).textCase(nil)
      }
    }
  }
}
struct Agenda: View {
  @EnvironmentObject var s: Store
  @Binding var setup: Bool
  @ScaledMetric var stripHeight: CGFloat = 62
  @State var selected: Date?
  @State var calendar = false
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    TimelineView(.everyMinute) { clock in
      let now = clock.date
      let cal = s.p.calendar
      let games = s.library.mine
      let live = games.filter { $0.phase.running && !$0.stale(now) }
      let marked = Set(games.map { cal.startOfDay(for: $0.start) })
      let next = games.first { $0.upcoming(now, cal) }
      let day = cal.startOfDay(for: selected ?? (live.isEmpty ? next?.start : nil) ?? now)
      let visible = games.filter { (!$0.phase.running || $0.stale(now)) && $0.start >= day }
      VStack(spacing: 0) {
        HStack {
          Button("Today") { selected = now }.font(.caption.bold()).frame(minHeight: 44)
          ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
              LazyHStack(spacing: 3) {
                ForEach(-60...120, id: \.self) { i in
                  let d = cal.date(byAdding: .day, value: i, to: day)!
                  Button {
                    selected = d
                  } label: {
                    VStack(spacing: 3) {
                      Text(s.p.format(d, "EEE")).font(.caption2)
                      Text(s.p.format(d, "d")).font(.headline.monospacedDigit())
                      Circle().frame(width: 4, height: 4).opacity(
                        marked.contains(d) ? 1 : 0)
                    }.frame(minWidth: 44, minHeight: 56).foregroundStyle(
                      i == 0 ? Color.white : Color.primary
                    ).background(
                      i == 0 ? Color(red: 0, green: 0.44, blue: 0.30) : .clear,
                      in: RoundedRectangle(cornerRadius: 12))
                  }.id(i).accessibilityLabel(s.p.day(d))
                }
              }
            }.frame(height: stripHeight).onChange(of: day, initial: true) { _, _ in
              withAnimation(reduced ? nil : .easeOut) { proxy.scrollTo(0, anchor: .center) }
            }
          }
          Button("Calendar", systemImage: "calendar") { calendar = true }.labelStyle(.iconOnly)
            .frame(width: 44, height: 44)
        }.padding(.leading, 12).padding(.bottom, 8)
        List {
          if s.p.follows.isEmpty {
            Button("Choose teams", systemImage: "plus.circle") { setup = true }
          } else {
            if !live.isEmpty {
              Section("In progress") {
                ForEach(live) { m in
                  VStack(alignment: .leading) {
                    Text(s.p.day(m.start) + " · " + m.league.name).font(.caption)
                    FixtureRow(m: m)
                  }
                }
              }
            }
            if !games.contains(where: { cal.isDate($0.start, inSameDayAs: day) }) {
              Text(
                s.library.records.isEmpty
                  ? "No cached fixtures. Add a key in Settings or a match in Explore."
                  : visible.isEmpty
                    ? "No later fixtures cached" : "Nothing on this date. Next available below."
              ).foregroundStyle(.secondary).font(.subheadline)
            }
            GameList(games: visible, next: next?.id)
          }
          if let d = s.library.synced.values.max() {
            Text("Updated " + s.p.format(d, "d MMM HH:mm")).font(.caption).foregroundStyle(
              .secondary)
          }
        }.id(day).contentMargins(.top, 6, for: .scrollContent)
      }.sheet(isPresented: $calendar) {
        CalendarSheet(date: Binding(get: { day }, set: { selected = $0 }))
      }
    }
  }
}
struct CalendarSheet: View {
  @EnvironmentObject var s: Store
  @Binding var date: Date
  var body: some View {
    NavigationStack {
      DatePicker("Date", selection: $date, displayedComponents: .date).datePickerStyle(.graphical)
        .environment(\.calendar, s.p.calendar).environment(\.timeZone, s.p.tz).toolbar { Done() }
        .padding()
    }.presentationDetents([.medium, .large])
  }
}
