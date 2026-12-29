import SwiftUI

struct PickerFlow: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @State var sport = Sport.cricket
  @State var selected = Set<String>()
  @State var interests = Set<String>()
  @State var query = ""
  @State var step = 0
  @State var scope: String?
  var options: [Item] { s.items.filter { $0.sport == sport && $0.matches(query) } }
  func choose(_ id: String) { if !selected.insert(id).inserted { selected.remove(id) } }
  func scopeButton(_ id: String, _ name: String) -> some View {
    Button(selected.contains(id) ? "✓ All " + name : "Follow all " + name) {
      if selected.contains(id) { choose(id) } else { scope = id }
    }
  }
  var body: some View {
    NavigationStack {
      VStack {
        if step == 0 {
          HStack {
            ForEach(Sport.allCases) { item in
              Button {
                sport = item
                query = ""
              } label: {
                VStack {
                  Image(systemName: item.symbol).font(.title2)
                  Text(item.id).font(.subheadline.bold())
                }.padding(.vertical, 10).frame(maxWidth: .infinity).background(
                  sport == item ? Color.emerald.opacity(0.14) : .clear,
                  in: RoundedRectangle(cornerRadius: 16))
              }
            }
          }
          TextField("Search teams and competitions", text: $query).textFieldStyle(.roundedBorder)
          Toggle(
            "Recommend " + sport.id,
            isOn: Binding(
              get: { interests.contains(sport.id) },
              set: { if $0 { interests.insert(sport.id) } else { interests.remove(sport.id) } })
          ).font(.subheadline)
          ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))]) {
              ForEach(options.filter { !$0.league }) { item in
                Button {
                  choose(item.id)
                } label: {
                  VStack {
                    Crest(item: item)
                    Text(item.name).font(.subheadline.bold())
                    Image(
                      systemName: selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                  }
                  .padding(8).frame(maxWidth: .infinity, minHeight: 108).background(
                    Color(uiColor: .secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 15))
                }
              }
            }
            if sport == .cricket && query.isEmpty {
              Button("Select both Proteas teams") {
                selected.formUnion([Catalog.men, Catalog.women])
              }.padding(8)
            }
            Divider()
            VStack(spacing: 16) {
              ForEach(options.filter(\.league)) { item in scopeButton(item.id, item.name) }
              scopeButton(sport.id, sport.id)
            }.padding()
          }
          Button("Review selections (\(selected.count))") { step = 1 }.buttonStyle(
            .borderedProminent)
        } else if step == 1 {
          List {
            ForEach(Sport.allCases) { sp in
              Section(sp.id) {
                if selected.contains(sp.id) { Text("All " + sp.id) }
                ForEach(s.items.filter { $0.sport == sp && selected.contains($0.id) }) { item in
                  Text((item.league ? "All " : "") + item.name)
                }
              }
            }
            if selected.isEmpty { Text("No follows selected") }
          }
          Button("Confirm follows") {
            s.change {
              $0.follows = selected
              $0.interests = interests
              $0.excluded.subtract(selected)
              $0.pins.formIntersection(selected)
            }
            step = 2
          }.buttonStyle(.borderedProminent)
        } else {
          Spacer()
          Image(systemName: "bell.badge").font(.largeTitle).foregroundStyle(Color.emerald)
          Text("Remind me 30 minutes before followed matches.").multilineTextAlignment(.center)
          Button("Enable reminders") {
            s.change { $0.offset = 30 }
            Task { await s.permissions(request: true) }
            finish()
          }.buttonStyle(.borderedProminent)
          Button("Keep current settings") { finish() }
          Spacer()
        }
      }.padding().navigationTitle(["Choose teams", "Your follows", "Reminders"][step])
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(step == 1 ? "Back" : "Skip") { if step == 1 { step = 0 } else { finish() } }
          }
        }
        .confirmationDialog(
          "Include every match in this competition or sport, even if neither team is followed?",
          isPresented: Binding(get: { scope != nil }, set: { if !$0 { scope = nil } }),
          titleVisibility: .visible, presenting: scope
        ) { id in Button("Follow all") { choose(id) } }
    }.onAppear {
      selected = s.p.follows
      interests = s.p.interests
    }
  }
  func finish() {
    s.change { $0.onboarded = true }
    dismiss()
  }
}
struct FollowButton: View {
  @EnvironmentObject var s: Store
  let item: Item
  @State var ask = false
  var body: some View {
    let active = s.p.follows.contains(item.id)
    Button(active ? "Unfollow" : item.league ? "Follow all" : "Follow") {
      if item.league && !active { ask = true } else { s.follow(item.id) }
    }.confirmationDialog(
      "Include every match in " + item.name + "?", isPresented: $ask, titleVisibility: .visible
    ) { Button("Follow all") { s.follow(item.id) } }
  }
}
struct Recommendations: View {
  @EnvironmentObject var s: Store
  var body: some View {
    let games = s.library.ranked(Date())
    List {
      if games.isEmpty { Text("No suggestions cached").foregroundStyle(.secondary) }
      ForEach(games) { m in
        Section(s.p.day(m.start) + " · " + m.league.name) {
          FixtureRow(m: m)
          HStack {
            Menu("Follow") {
              Button(m.a.name) { s.follow(m.a.id) }
              Button(m.b.name) { s.follow(m.b.id) }
            }
            Spacer()
            Button("Less like this") { s.change { $0.reduced.insert(m.league.id) } }
            Spacer()
            Button("Hide") { s.change { $0.hiddenSuggestions.insert(m.id) } }
          }.buttonStyle(.borderless).font(.subheadline)
        }
      }
    }
  }
}
struct Explore: View {
  @EnvironmentObject var s: Store
  @State var query = ""
  @State var sport: Sport?
  @State var date: Date?
  @State var live = false
  @State var calendar = false
  @State var manual = false
  func matches(_ item: Item) -> Bool {
    item.matches(query) || item.sport.id.localizedCaseInsensitiveContains(query)
  }
  var games: [Match] {
    s.library.games.filter { m in
      (sport == nil || sport == m.sport) && (!live || m.phase.running && !m.stale(Date()))
        && (date.map { s.p.calendar.isDate(m.start, inSameDayAs: $0) } ?? true)
        && (matches(m.a) || matches(m.b) || matches(m.league)
          || m.title.localizedCaseInsensitiveContains(query)
          || m.stage.localizedCaseInsensitiveContains(query))
    }
  }
  var body: some View {
    List {
      HStack {
        Picker("Sport", selection: $sport) {
          Text("All sports").tag(nil as Sport?)
          ForEach(Sport.allCases) { Text($0.id).tag(Optional($0)) }
        }.labelsHidden()
        Toggle("Live", isOn: $live).toggleStyle(.button)
        Spacer()
        Button("Calendar", systemImage: "calendar") {
          date = date ?? Date()
          calendar = true
        }.labelStyle(.iconOnly)
        Button("Add fixture", systemImage: "plus") { manual = true }.labelStyle(.iconOnly).padding(
          .leading, 10)
      }.buttonStyle(.borderless)
      if let date { Button(s.p.day(date) + " ×") { self.date = nil } }
      GameList(games: games)
      if date == nil && !live {
        ForEach(Sport.allCases.filter { sport == nil || sport == $0 }) { sp in
          Section(sp.id) {
            ForEach(s.items.filter { $0.sport == sp && matches($0) }) { item in
              NavigationLink(value: item) {
                HStack {
                  Crest(item: item)
                  Text(item.name)
                }
              }
            }
          }
        }
      }
    }.searchable(text: $query, prompt: "Teams, leagues or matches")
      .sheet(isPresented: $calendar) {
        CalendarSheet(date: Binding(get: { date ?? Date() }, set: { date = $0 }))
      }
      .sheet(isPresented: $manual) { Manual() }
  }
}
struct Profile: View {
  @EnvironmentObject var s: Store
  let item: Item
  var body: some View {
    let games = s.library.games.filter { $0.ids.contains(item.id) }
    List {
      FollowButton(item: item)
      Button(s.p.excluded.contains(item.id) ? "Remove exclusion" : "Exclude from For You") {
        s.change { if !$0.excluded.insert(item.id).inserted { $0.excluded.remove(item.id) } }
      }
      if !s.p.spoiler, let m = games.last(where: { !$0.table.isEmpty || !$0.lineup.isEmpty }) {
        Lines(title: "Standings · " + m.league.name, lines: m.table)
        Lines(title: "Lineups · " + s.p.day(m.start), lines: m.lineup)
      }
      if games.isEmpty { Text("No cached fixtures") }
      GameList(games: games.filter { !$0.phase.finished })
      if games.contains(where: { $0.phase.finished }) {
        Section("Results") {
          ForEach(games.reversed().filter { $0.phase.finished }) { m in
            Text(s.p.day(m.start) + " · " + m.league.name).font(.caption)
            FixtureRow(m: m)
          }
        }
      }
    }.navigationTitle(item.name)
  }
}
struct Following: View {
  @EnvironmentObject var s: Store
  @State var picker = false
  var body: some View {
    List {
      Button("Choose teams", systemImage: "plus") { picker = true }
      ForEach(Sport.allCases) { sp in
        Section(sp.id) {
          if s.p.follows.contains(sp.id) { Button("Unfollow all " + sp.id) { s.follow(sp.id) } }
          ForEach(
            s.items.filter { $0.sport == sp && s.p.follows.contains($0.id) }.sorted {
              s.p.pins.contains($0.id) && !s.p.pins.contains($1.id)
            }
          ) { item in
            NavigationLink(value: item) {
              HStack {
                Crest(item: item)
                Text(item.name)
                if s.p.pins.contains(item.id) { Image(systemName: "pin.fill") }
              }
            }
            .swipeActions {
              Button("Unfollow", role: .destructive) { s.follow(item.id) }
              Button("Pin") {
                s.change { if !$0.pins.insert(item.id).inserted { $0.pins.remove(item.id) } }
              }.tint(.emerald)
            }
            NavigationLink("Alerts · " + item.name) { Form { Offset(scope: item.id) } }
          }
        }
      }
      Section("Saved matches") {
        ForEach(s.library.games.filter { s.p.saved.contains($0.id) }) { m in
          Text(s.p.day(m.start)).font(.caption)
          FixtureRow(m: m)
        }
      }
      Section("Exclusions") {
        ForEach(s.p.excluded.sorted(), id: \.self) { id in
          Button(
            "Restore " + (s.items.first { $0.id == id }?.name ?? s.library.records[id]?.title ?? id)
          ) { s.change { $0.excluded.remove(id) } }
        }
      }
    }.sheet(isPresented: $picker) { PickerFlow() }
  }
}
struct Manual: View {
  @EnvironmentObject var s: Store
  @Environment(\.dismiss) var dismiss
  @State var sport = Sport.cricket
  @State var a = ""
  @State var b = ""
  @State var league = ""
  @State var venue = ""
  @State var error = ""
  @State var time = Date()
  @State var tbc = false
  func selection(_ label: String, _ id: Binding<String>, competition: Bool = false) -> some View {
    Picker(label, selection: id) {
      Text("Choose").tag("")
      ForEach(s.items.filter { $0.sport == sport && $0.league == competition }) {
        Text($0.name).tag($0.id)
      }
      Text("New…").tag("new")
    }
  }
  @State var newA = ""
  @State var newB = ""
  @State var newLeague = ""
  func resolve(_ id: String, _ value: String, competition: Bool = false) -> Item? {
    if id != "new" { return s.items.first { $0.id == id && $0.sport == sport } }
    let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if name.isEmpty { return nil }
    return s.items.first {
      $0.sport == sport && $0.league == competition && Catalog.key($0.name) == Catalog.key(name)
    } ?? Catalog.resolve(name, sport, league: competition)
      ?? Item(id: "local.item." + UUID().uuidString, name: name, sport: sport, league: competition)
  }
  var body: some View {
    NavigationStack {
      Form {
        Picker("Sport", selection: $sport) { ForEach(Sport.allCases) { Text($0.id).tag($0) } }
          .onChange(of: sport) { _, _ in
            a = ""
            b = ""
            league = ""
          }
        selection("Team", $a)
        if a == "new" { TextField("Team name", text: $newA) }
        selection("Opponent", $b)
        if b == "new" { TextField("Opponent name", text: $newB) }
        selection("Competition", $league, competition: true)
        if league == "new" { TextField("Competition name", text: $newLeague) }
        TextField("Venue", text: $venue)
        Toggle("Time TBC", isOn: $tbc)
        DatePicker(
          s.p.tz.identifier, selection: $time,
          displayedComponents: tbc ? [.date] : [.date, .hourAndMinute]
        ).environment(\.timeZone, s.p.tz)
        if !error.isEmpty { Text(error) }
        Button("Save fixture") { save() }
      }.navigationTitle("Local fixture").toolbar { Done() }
    }
  }
  func save() {
    guard let x = resolve(a, newA), let y = resolve(b, newB),
      let l = resolve(league, newLeague, competition: true), x.name != y.name
    else {
      error = "Choose two different teams and a competition."
      return
    }
    let start =
      tbc
      ? s.p.calendar.startOfDay(for: time)
      : Date(timeIntervalSince1970: floor(time.timeIntervalSince1970 / 60) * 60)
    guard
      !s.library.games.contains(where: {
        Set([$0.a.id, $0.b.id]) == Set([x.id, y.id]) && abs($0.start.timeIntervalSince(start)) < 60
      })
    else {
      error = "Fixture already saved."
      return
    }
    let match = Match(
      id: "local." + UUID().uuidString, a: x, b: y, league: l, start: start, updated: Date(),
      tbc: tbc, venue: venue)
    s.library.merge([match])
    s.commit()
    dismiss()
  }
}
