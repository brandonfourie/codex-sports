import Foundation

enum Sport: String, Codable, CaseIterable, Identifiable {
  case cricket = "Cricket"
  case rugby = "Rugby"
  case football = "Football"
  var id: String { rawValue }
  var symbol: String {
    switch self {
    case .cricket: "cricket.ball"
    case .football: "soccerball"
    case .rugby: "figure.rugby"
    }
  }
  var provider: String { self == .cricket ? "Cricket Data" : "API-Sports · " + id }
}
struct Item: Identifiable, Codable, Hashable {
  var id: String
  var name: String
  var sport: Sport
  var league = false
  var aliases: [String] = []
  func matches(_ query: String) -> Bool {
    query.isEmpty || ([name] + aliases).contains { $0.localizedCaseInsensitiveContains(query) }
  }
}
enum Catalog {
  static let men = "c.sa", women = "c.saw"
  static let base: [Item] = {
    var list = [Item]()
    func add(_ sport: Sport, _ league: Bool, _ entries: [String]) {
      for entry in entries {
        let parts = entry.components(separatedBy: "|")
        list.append(
          Item(
            id: parts[0], name: parts[1], sport: sport, league: league,
            aliases: Array(parts.dropFirst(2))))
      }
    }
    add(
      .cricket, false,
      [
        "c.sa|Proteas Men|South Africa|South Africa Men|Proteas|RSA",
        "c.saw|Proteas Women|South Africa Women|South Africa W|South Africa Women’s|Proteas W",
        "c.mi|MI Cape Town", "c.js|Joburg Super Kings", "c.pc|Pretoria Capitals",
        "c.se|Sunrisers Eastern Cape", "c.pr|Paarl Royals",
        "c.ds|Durban's Super Giants|Durban Super Giants",
      ])
    add(
      .rugby, false,
      [
        "r.sa|Springboks|South Africa|South Africa Men",
        "r.saw|Springbok Women|South Africa Women|South Africa W",
        "r.b|Bulls|Blue Bulls|Vodacom Bulls", "r.s|Sharks|Natal Sharks|Hollywoodbets Sharks",
        "r.st|Stormers|DHL Stormers", "r.l|Lions|Emirates Lions",
      ])
    add(
      .football, false,
      [
        "f.sa|Bafana Bafana|South Africa",
        "f.saw|Banyana Banyana|South Africa W|South Africa Women", "f.k|Kaizer Chiefs",
        "f.o|Orlando Pirates", "f.m|Mamelodi Sundowns", "f.a|Arsenal", "f.l|Liverpool",
        "f.u|Manchester United|Man United|Man Utd", "f.c|Manchester City|Man City", "f.ch|Chelsea",
      ])
    add(
      .cricket, true,
      [
        "c.int|International cricket", "c.icc|ICC events", "c.20|SA20|SA20 League",
        "c.4|CSA 4-Day Series", "c.1|CSA One-Day Cup", "c.t|CSA T20",
      ])
    add(
      .rugby, true,
      [
        "r.test|International Tests|Friendly International",
        "r.testw|Women's Tests|Friendly International Women",
        "r.rc|Rugby Championship|The Rugby Championship", "r.6|Six Nations",
        "r.wc|Rugby World Cup|World Cup", "r.ww|World Cup Women",
        "r.urc|United Rugby Championship|URC", "r.cc|Currie Cup",
      ])
    add(
      .football, true,
      [
        "f.epl|English Premier League|Premier League|EPL",
        "f.psl|South African Premiership|Premier Soccer League|PSL|Betway Premiership",
        "f.cup|Nedbank Cup|Cup", "f.8|MTN 8|8 Cup", "f.lc|League Cup", "f.int|Friendlies",
        "f.w|Friendlies Women", "f.af|Africa Cup of Nations",
        "f.afq|Africa Cup of Nations - Qualification",
        "f.aw|Africa Cup of Nations Women|Africa Cup of Nations - Women",
        "f.q|World Cup - Qualification Africa", "f.wc|World Cup",
        "f.ww|World Cup Women|World Cup - Women",
      ])
    return list
  }()
  static func key(_ text: String) -> String {
    text.folding(
      options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en")
    ).trimmingCharacters(in: .whitespacesAndNewlines)
  }
  static func resolve(_ name: String, _ sport: Sport, league: Bool = false) -> Item? {
    base.first { item in
      item.sport == sport && item.league == league
        && ([item.name] + item.aliases).contains { key($0) == key(name) }
    }
  }
  static func items(_ matches: [Match]) -> [Item] {
    var seen = Set<String>()
    return (base + matches.flatMap { [$0.a, $0.b, $0.league] }).filter {
      seen.insert($0.id).inserted
    }
  }
}
enum Phase: String, Codable {
  case scheduled = "Scheduled"
  case live = "Live"
  case pause = "Break"
  case rain = "Rain delay"
  case final = "Final"
  case postponed = "Postponed"
  case cancelled = "Cancelled"
  case abandoned = "Abandoned"
  case unknown = "Unconfirmed"
  var running: Bool { self == .live || self == .pause || self == .rain }
  var finished: Bool { [.final, .cancelled, .abandoned].contains(self) }
}
struct Innings: Codable, Hashable {
  var label: String
  var runs: Int
  var wickets: Int?
  var balls: Int?
  static func legalBalls(_ overs: String) -> Int? {
    let p = overs.split(separator: ".")
    guard let first = p.first, let n = Int(first), n >= 0, n < 100000, p.count <= 2 else {
      return nil
    }
    let remainder = p.count == 1 ? 0 : (p[1].count == 1 ? Int(p[1]) : nil)
    guard let b = remainder, (0...5).contains(b) else { return nil }
    return n * 6 + b
  }
  var score: String {
    String(runs) + (wickets.map { "/\($0)" } ?? "") + (balls.map { " (\($0/6).\($0%6))" } ?? "")
  }
}
struct Match: Identifiable, Codable, Hashable {
  var id: String
  var a: Item
  var b: Item
  var league: Item
  var start: Date
  var updated: Date
  var tbc = false
  var phase: Phase = .scheduled
  var venue = ""
  var stage = ""
  var period = ""
  var home: String?
  var away: String?
  var innings: [Innings] = []
  var timeline: [String] = []
  var lineup: [String] = []
  var table: [String] = []
  var sourceLeague = "", season = ""
  var remoteA = "", remoteB = ""
  var sport: Sport { league.sport }
  var manual: Bool { id.hasPrefix("local.") }
  var ids: Set<String> { [a.id, b.id, league.id, sport.id] }
  var title: String { "\(a.name) v \(b.name)" }
  var link: URL { URL(string: "matchday://game/" + id)! }
  static func route(_ url: URL) -> String? {
    url.scheme == "matchday" && url.host == "game" ? url.lastPathComponent : nil
  }
  func stale(_ now: Date) -> Bool { phase.running && now.timeIntervalSince(updated) > 900 }
  func upcoming(_ now: Date, _ calendar: Calendar) -> Bool {
    phase == .scheduled
      && (tbc ? calendar.startOfDay(for: start) >= calendar.startOfDay(for: now) : start >= now)
  }
  func status(_ now: Date, _ p: Prefs) -> String {
    if p.hidden(self)
      && (phase.running || phase == .final || phase == .unknown || phase == .abandoned)
    {
      return "Spoilers hidden"
    }
    if stale(now) { return "Last report" }
    if phase == .scheduled { return tbc ? "TBC" : p.time(start) }
    return period.isEmpty ? phase.rawValue : phase.rawValue + " · " + period
  }
}
struct Prefs: Codable {
  var onboarded = false
  var follows = Set<String>(), excluded = Set<String>(), saved = Set<String>(), pins = Set<String>()
  var interests = Set<String>(), hiddenSuggestions = Set<String>(), reduced = Set<String>()
  var tab = 0, week = 2
  var zone = "Africa/Johannesburg"
  var hours24 = true, compact = false, crests = true, haptics = true, spoiler = false
  var revealed = Set<String>()
  var theme = 0
  var offset = -1
  var overrides = [String: Int]()
  var quiet = false, quietStart = 22, quietEnd = 7
  var events = false, offline = false, cellular = true, background = true, poll = true
  var widgetCount = 5, activities = true
  var tz: TimeZone { zone == "Device" ? .current : (TimeZone(identifier: zone) ?? .gmt) }
  var calendar: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = tz
    c.firstWeekday = week
    return c
  }
  func format(_ d: Date, _ pattern: String) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_ZA")
    f.timeZone = tz
    f.dateFormat = pattern
    return f.string(from: d)
  }
  func time(_ d: Date) -> String { format(d, hours24 ? "HH:mm" : "h:mm a") }
  func day(_ d: Date) -> String { format(d, "EEE, d MMM yyyy") }
  func hidden(_ m: Match) -> Bool { spoiler && !revealed.contains(m.id) }
  func accepts(_ m: Match) -> Bool {
    !m.ids.isDisjoint(with: follows) && excluded.isDisjoint(with: m.ids.union([m.id]))
  }
  func silence(_ d: Date) -> Bool {
    let hour = calendar.component(.hour, from: d)
    return quiet
      && (quietStart < quietEnd
        ? hour >= quietStart && hour < quietEnd : hour >= quietStart || hour < quietEnd)
  }
  func minutes(_ m: Match) -> Int {
    if let special = overrides[m.id] { return special }
    guard accepts(m) else { return -1 }
    let team = [m.a, m.b].compactMap { overrides[$0.id] }.max()
    return team ?? overrides[m.league.id] ?? overrides[m.sport.id] ?? offset
  }
  mutating func toggle(_ id: String) {
    if follows.remove(id) == nil {
      follows.insert(id)
      excluded.remove(id)
    } else {
      pins.remove(id)
    }
  }
}
struct Library: Codable {
  var prefs = Prefs()
  var records = [String: Match]()
  var synced = [String: Date]()
  // Keep the provider record intact when a manually entered game is later confirmed.
  // The local version stays accessible and retains its saved links and alert preferences.
  var games: [Match] {
    let local = records.values.filter(\.manual)
    let unique = records.values.filter { m in
      m.manual
        || !local.contains { other in
          other.league.id == m.league.id && Set([other.a.id, other.b.id]) == Set([m.a.id, m.b.id])
            && abs(other.start.timeIntervalSince(m.start)) < 60
        }
    }

    return unique.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start < $1.start }
  }
  var mine: [Match] { games.filter(prefs.accepts) }
  func ranked(_ now: Date) -> [Match] {
    func rank(_ m: Match) -> Int {
      var points = m.start.timeIntervalSince(now) < 86400 ? 6 : 0
      if !m.ids.isDisjoint(with: prefs.interests) { points += 5 }
      if m.ids.contains(where: { $0.hasSuffix(".sa") || $0.hasSuffix(".saw") })
        || ["c.20", "r.urc", "r.cc", "f.psl", "f.cup", "c.4", "c.t", "c.1"].contains(m.league.id)
      {
        points += 7
      }
      if m.stage.localizedCaseInsensitiveContains("final") { points += 4 }
      if prefs.reduced.contains(m.league.id) { points -= 20 }
      return points
    }
    let cal = prefs.calendar
    return games.filter {
      !prefs.accepts($0) && prefs.follows.isDisjoint(with: $0.ids)
        && !prefs.hiddenSuggestions.contains($0.id) && $0.upcoming(now, cal)
    }.sorted { rank($0) > rank($1) }
  }
  mutating func merge(_ batch: [Match]) {
    for var m in batch {
      if let old = records[m.id] {
        guard old.updated <= m.updated else { continue }
        if m.venue.isEmpty { m.venue = old.venue }
        if m.sourceLeague.isEmpty { m.sourceLeague = old.sourceLeague }
        if m.season.isEmpty { m.season = old.season }
        if m.table.isEmpty { m.table = old.table }
        if m.timeline.isEmpty { m.timeline = old.timeline }
        if m.lineup.isEmpty { m.lineup = old.lineup }
        if m.phase == .unknown && old.phase != .unknown { continue }
        if old.phase == .final && m.phase != .final { continue }
        if m.phase.running || m.phase == .final {
          if m.innings.isEmpty { m.innings = old.innings }
          m.home = m.home ?? old.home
          m.away = m.away ?? old.away
        }
      }
      records[m.id] = m
    }
  }
  func liveCandidates(_ sport: Sport, now: Date) -> [Match] {
    games.filter { m in
      m.sport == sport && !m.manual
        && (m.phase.running
          || (m.phase == .scheduled && !m.tbc && m.start.timeIntervalSince(now) <= 900
            && m.start.timeIntervalSince(now) >= -7200))
    }.sorted { a, b in
      if prefs.accepts(a) != prefs.accepts(b) { return prefs.accepts(a) }
      return a.updated < b.updated
    }
  }
  func widget(_ now: Date, mode: Int) -> [Match] {
    let c = prefs.calendar
    let filtered = mine.filter { m in
      switch mode {
      case 1: return c.isDate(m.start, inSameDayAs: now) || (m.phase.running && !m.stale(now))
      case 2: return m.phase.running || m.phase == .final
      default: return (m.phase.running && !m.stale(now)) || m.upcoming(now, c)
      }
    }
    return filtered.sorted { a, b in
      if a.phase.running != b.phase.running { return a.phase.running }
      return mode == 2 ? a.start > b.start : a.start < b.start
    }
  }
  func save(to url: URL) throws { try JSONEncoder().encode(self).write(to: url, options: .atomic) }
  static func read(_ url: URL) throws -> Library {
    try JSONDecoder().decode(Library.self, from: Data(contentsOf: url))
  }
}
struct Alert: Equatable {
  let id: String
  let when: Date
  let game: String
  let text: String
}
struct ReminderChanges {
  let remove: [String]
  let schedule: [Alert]
  init(pending: [Alert], desired: [Alert]) {
    let ids = Set(desired.map(\.id))
    remove = pending.map(\.id).filter { $0.hasPrefix("kick.") && !ids.contains($0) }
    schedule = desired.filter { !pending.contains($0) }
  }
}
extension Library {
  func reminders(_ now: Date, allowed: Bool = true) -> [Alert] {
    guard allowed else { return [] }
    return Array(
      games.compactMap { m -> Alert? in
        let minutes = prefs.minutes(m)
        guard m.phase == .scheduled, !m.tbc, minutes >= 0 else { return nil }
        let date = m.start.addingTimeInterval(-Double(minutes) * 60)
        guard date > now, !prefs.silence(date) else { return nil }
        return Alert(
          id: "kick." + m.id, when: date, game: m.id,
          text: m.title + " · " + prefs.day(m.start) + " " + prefs.time(m.start))
      }.sorted { $0.when < $1.when }.prefix(60))
  }
}
