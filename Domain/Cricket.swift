import Foundation

struct Cricket: ScheduleProvider {
  let sport = Sport.cricket
  func test(_ client: any Requests, key: String) async throws {
    _ = try await client.get("series", ["offset": "0"], key)
  }
  func category(_ name: String) -> Item? {
    let title = Catalog.key(name)
    let patterns = [
      ("sa20", "c.20"), ("4-day", "c.4"), ("4 day", "c.4"), ("one-day cup", "c.1"),
      ("one day cup", "c.1"), ("t20", "c.t"),
    ]
    if title.contains("icc ") || title.hasPrefix("icc") {
      return Catalog.base.first { $0.id == "c.icc" }
    }
    if let pair = patterns.first(where: {
      title.contains($0.0) && ($0.1 == "c.20" || title.contains("csa"))
    }) {
      return Catalog.base.first { $0.id == pair.1 }
    }
    if (title.contains("tour of") || title.contains("tri-series"))
      && ![
        "under", "u19", " a tour", "tour of south africa a", "u-19", "a team", "emerging",
        "legends", "xi ", "academy",
      ].contains(
        where: title.contains)
    {
      return Catalog.base.first { $0.id == "c.int" }
    }
    return nil
  }
  func decode(_ row: Row, series: String, now: Date) -> Match? {
    guard let league = category(series), let teams = row["teams"] as? [String], teams.count == 2,
      !row.str("id").isEmpty, row.str("id").allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }),
      !teams.contains(""), !teams.contains("TBC")
    else { return nil }
    let label = (series + " " + row.str("name")).lowercased()
    let women =
      label.contains("women")
      || teams.contains { $0.hasSuffix(" W") || $0.lowercased().contains("women") }
    let youth = ["u19", "under-19", "under 19", "u-19"].contains(where: label.contains)
    func team(_ value: String) -> Item {
      var name = value
      if women && !name.lowercased().contains("women") && !name.hasSuffix(" W") { name += " Women" }
      if youth && !name.lowercased().contains("19") { name += " U19" }
      if ["c.icc", "c.int"].contains(league.id), let item = Catalog.resolve(name, .cricket) {
        return item
      }
      let slug =
        Catalog.key(name).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
      return Catalog.resolve(name, .cricket).flatMap {
        $0.id == Catalog.men || $0.id == Catalog.women ? nil : $0
      } ?? Item(id: "cricket.team." + slug, name: name, sport: .cricket)
    }
    let raw = row.str("dateTimeGMT")
    let iso = ISO8601DateFormatter()
    let time = iso.date(from: raw) ?? iso.date(from: raw + "Z")
    guard let start = time ?? iso.date(from: row.str("date") + "T00:00:00Z") else { return nil }
    let status = row.str("status")
    let s = status.lowercased()
    var m = Match(
      id: "Cricket." + row.str("id"), a: team(teams[0]), b: team(teams[1]), league: league,
      start: start, updated: now)
    guard m.a.id != m.b.id else { return nil }
    m.tbc = time == nil || s.contains("tbc") || s.contains("tbd")
    m.stage = [
      series, row.str("matchType").uppercased(),
      row.str("name").components(separatedBy: ", ").dropFirst().joined(separator: ", "),
    ].filter { !$0.isEmpty }.joined(separator: " · ")
    m.venue = row.str("venue")
    if s.contains("postpon") {
      m.phase = .postponed
    } else if s.contains("cancel") {
      m.phase = .cancelled
    } else if s.contains("abandon") {
      m.phase = .abandoned
    } else if row["matchEnded"] as? Bool == true
      || [" won by", "match drawn", "match tied", "no result"].contains(where: s.contains)
    {
      m.phase = .final
    } else if s.contains("rain") {
      m.phase = .rain
    } else if ["stumps", "break", "lunch", "tea break"].contains(where: s.contains) {
      m.phase = .pause
    } else if s.contains("not started") || m.tbc || row["matchStarted"] as? Bool == false
      || s.contains("scheduled")
    {
      m.phase = .scheduled
    } else if row["matchStarted"] as? Bool == true
      || ["live", "in progress", "day "].contains(where: s.contains)
    {
      m.phase = .live
    } else {
      m.phase = .unknown
    }
    if m.phase != .scheduled { m.period = status }
    m.innings = row.rows("score").compactMap { entry in
      guard let runs = Int(entry.str("r")) else { return nil }
      return Innings(
        label: entry.str("inning"), runs: runs, wickets: Int(entry.str("w")),
        balls: Innings.legalBalls(entry.str("o")))
    }
    for (i, name) in teams.enumerated() {
      let values = m.innings.filter {
        Catalog.key($0.label.components(separatedBy: " Inning")[0]) == Catalog.key(name)
      }.map(\.score)
      if !values.isEmpty {
        if i == 0 {
          m.home = values.joined(separator: " & ")
        } else {
          m.away = values.joined(separator: " & ")
        }
      }
    }
    return m
  }
  func sync(_ client: any Requests, key: String, library: Library, now: Date, liveOnly: Bool) async
    -> Batch
  {
    var batch = Batch()
    let prior = library.games.filter { $0.sport == .cricket && !$0.manual }
    do {
      if liveOnly {
        for m in library.liveCandidates(.cricket, now: now).prefix(5) {
          let root = try await client.get("match_info", ["id": String(m.id.dropFirst(8))], key)
          if let updated = decode(
            root.obj("data"), series: m.stage.components(separatedBy: " · ")[0], now: now)
          {
            batch.matches.append(updated)
          } else {
            batch.issue = .response
          }
        }
        return batch
      }
      var series = [Row]()
      let needsSA = !library.prefs.follows.isDisjoint(with: [Catalog.men, Catalog.women])
      let noNext = !prior.contains {
        library.prefs.accepts($0) && $0.upcoming(now, library.prefs.calendar)
      }
      var searches = [String]()
      if needsSA { searches.append("South Africa") }
      if library.prefs.follows.contains("c.icc") || needsSA { searches.append("ICC") }
      if !library.prefs.follows.isDisjoint(with: ["c.4", "c.1", "c.t"]) { searches.append("CSA") }
      if library.prefs.follows.contains("c.20")
        || Catalog.base.contains(where: {
          $0.sport == .cricket && !$0.league && ![Catalog.men, Catalog.women].contains($0.id)
            && library.prefs.follows.contains($0.id)
        })
      {
        searches.append("SA20")
      }
      searches.append("")
      var available = 9
      for search in searches {
        var offset = 0
        for _ in 0..<(noNext && search == "South Africa" ? 3 : 1) {
          guard available > 3 else { break }
          available -= 1
          var params = ["offset": String(offset)]
          if !search.isEmpty { params["search"] = search }
          let root = try await client.get("series", params, key)
          let rows = root.rows("data")
          series += rows
          offset += rows.count
          if rows.isEmpty || offset >= (Int(root.obj("info").str("totalRows")) ?? 0) { break }
        }
      }
      var seen = Set<String>()
      let year = Calendar(identifier: .gregorian).component(.year, from: now)
      var jobs = [(String, String, Int)]()
      for row in series {
        let name = row.str("name")
        let id = row.str("id")
        guard let league = category(name), !id.isEmpty, seen.insert(id).inserted else { continue }
        let years = name.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap {
          Int($0)
        }.filter { $0 >= 1900 }
        if let y = years.max(), y < year - 1 || y > year + 1 { continue }
        let relevant =
          (needsSA
            && (name.localizedCaseInsensitiveContains("South Africa") || league.id == "c.icc"))
          || library.prefs.follows.contains(league.id)
        let known = prior.filter { $0.sourceLeague == id }
        let soon = known.contains {
          $0.phase.running || abs($0.start.timeIntervalSince(now)) < 86400 * 30
        }
        let fresh = known.contains { now.timeIntervalSince($0.updated) < 21600 }
        let squad = name.lowercased().contains("women") ? Catalog.women : Catalog.men
        let focus =
          library.prefs.follows.contains(squad)
          && name.localizedCaseInsensitiveContains("South Africa")
        let weight =
          (focus ? -6 : 0) + (relevant ? 0 : 10) + (fresh ? 25 : 0) + (soon ? 0 : 2)
          + (years.contains(year - 1) ? 4 : 0)
        jobs.append((id, name, weight))
      }
      if jobs.isEmpty { throw Problem.response }
      for (id, name, _) in jobs.sorted(by: { $0.2 < $1.2 }).prefix(available) {
        let root = try await client.get("series_info", ["id": id, "offset": "0"], key)
        let data = root.obj("data")
        let rows = data.rows("matchList")
        if rows.count < (Int(data.obj("info").str("matches")) ?? 0) { batch.issue = .response }
        for row in rows {
          if var m = decode(row, series: name, now: now) {
            m.sourceLeague = id
            batch.matches.append(m)
          } else {
            batch.issue = .response
          }
        }
      }
    } catch { batch.issue = error as? Problem ?? .offline }
    return batch
  }
}
