import Foundation

struct SportsAPI: ScheduleProvider {
  let sport: Sport
  var path: String { sport == .rugby ? "games" : "fixtures" }
  func test(_ client: any Requests, key: String) async throws {
    let root = try await client.get("leagues", [:], key)
    guard !root.rows("response").isEmpty else { throw Problem.response }
  }
  func competition(_ row: Row) -> Item? {
    let name = sport == .football ? row.obj("league").str("name") : row.str("name")
    guard let league = Catalog.resolve(name, sport, league: true) else { return nil }
    let country = row.obj("country").str("name")
    if sport == .football {
      let expected =
        [
          "f.epl": "England", "f.psl": "South-Africa", "f.cup": "South-Africa",
          "f.8": "South-Africa", "f.lc": "South-Africa",
        ][league.id] ?? "World"
      guard
        country.replacingOccurrences(of: " ", with: "-") == expected
          || (expected == "World" && country == "Africa")
      else { return nil }
    } else if league.id == "r.cc" && country != "South Africa" && country != "South-Africa" {
      return nil
    }
    return league
  }
  func decode(_ row: Row, league: Item, now: Date, aliases: [String: Item] = [:]) -> Match? {
    let fixture = sport == .football ? row.obj("fixture") : row
    let status = fixture.obj("status")
    let code = status.str("short")
    let women = ["f.w", "f.aw", "f.ww", "r.ww", "r.testw"].contains(league.id)
    func team(_ side: String) -> Item? {
      let r = row.obj("teams").obj(side)
      let name = r.str("name")
      guard !name.isEmpty, Int(r.str("id")) != nil else { return nil }
      let id = sport.id + (women ? ".women.team." : ".team.") + r.str("id")
      if let known = aliases[id] { return known }
      let lookup =
        women && !name.hasSuffix(" W") && !name.hasSuffix(" Women") ? name + " Women" : name
      return Catalog.resolve(lookup, sport) ?? Item(id: id, name: lookup, sport: sport)
    }
    guard let a = team("home"), let b = team("away"), a.id != b.id, Int(fixture.str("id")) != nil,
      let seconds = Double(fixture.str("timestamp")), seconds > 0
    else { return nil }
    var m = Match(
      id: sport.id + "." + fixture.str("id"), a: a, b: b, league: league,
      start: Date(timeIntervalSince1970: seconds), updated: now)
    let phases: [Phase: [String]] = [
      .scheduled: ["NS", "TBD"], .live: ["1H", "2H", "ET", "P", "PT", "LIVE"],
      .pause: ["HT", "BT", "INT", "INTR", "SUSP"], .postponed: ["POST", "PST"],
      .cancelled: ["CANC"], .abandoned: ["ABD"], .final: ["FT", "AET", "PEN", "AW", "AWD", "WO"],
    ]
    m.phase = phases.first { $0.value.contains(code) }?.key ?? .unknown
    m.tbc = code == "TBD"
    m.venue = fixture.obj("venue").str("name")
    let info = row.obj("league")
    m.sourceLeague = info.str("id")
    m.season = info.str("season")
    m.stage = info.str("round")
    if m.phase.running || m.phase == .final {
      let scores = row.obj(sport == .football ? "goals" : "scores")
      m.home = (scores["home"] as? NSNumber)?.stringValue
      m.away = (scores["away"] as? NSNumber)?.stringValue
      m.period = code + (Int(status.str("elapsed")).map { " \($0)′" } ?? "")
    }
    m.timeline = row.rows("events").map {
      $0.obj("time").str("elapsed") + "′ " + $0.obj("player").str("name") + " · " + $0.str("detail")
    }
    for side in row.rows("lineups") {
      let names = side.rows("startXI").map { $0.obj("player").str("name") }
      if !names.isEmpty {
        m.lineup.append(side.obj("team").str("name") + " · " + names.joined(separator: ", "))
      }
    }
    return m
  }
  func sync(_ client: any Requests, key: String, library: Library, now: Date, liveOnly: Bool) async
    -> Batch
  {
    var batch = Batch()
    let existing = library.games.filter { $0.sport == sport && !$0.manual }
    var aliases = [String: Item]()
    for m in existing {
      if !m.remoteA.isEmpty {
        aliases[m.remoteA] = m.a
        aliases[m.remoteB] = m.b
      }
    }
    do {
      let year = Calendar(identifier: .gregorian).component(.year, from: now)
      var jobs = [(Item, [String: String], Int)]()
      if liveOnly {
        for m in library.liveCandidates(sport, now: now) {
          jobs.append(
            (
              m.league, ["id": String(m.id.split(separator: ".").last!)],
              library.prefs.accepts(m) ? 0 : 1
            ))
        }
      } else {
        let root = try await client.get("leagues", [:], key)
        for row in root.rows("response") {
          guard let league = competition(row) else { continue }
          let id = (sport == .football ? row.obj("league") : row).str("id")
          let seasons = row.rows("seasons").compactMap {
            Int($0.str(sport == .football ? "year" : "season"))
          }.filter { (year - 1...year + 1).contains($0) }
          for season in Set(seasons) {
            let known = existing.filter { $0.league.id == league.id && $0.season == String(season) }
            let followed =
              library.prefs.follows.contains(league.id)
              || known.contains(where: library.prefs.accepts)
            let national = [
              "r.test", "r.testw", "f.int", "f.w", "f.q", "f.afq", "f.af", "f.aw", "r.rc", "r.wc",
              "r.ww",
              "f.wc", "f.ww",
            ].contains(league.id)
            let nationalFollow =
              library.prefs.follows.contains(sport == .rugby ? "r.sa" : "f.sa")
              || library.prefs.follows.contains(sport == .rugby ? "r.saw" : "f.saw")
            let interest =
              followed || (national && nationalFollow)
              || (!national && !nationalFollow && league.id != "r.6")
            let age = known.map(\.updated).max().map { now.timeIntervalSince($0) } ?? 1e9
            let nextThirty = known.contains {
              library.prefs.accepts($0) && $0.upcoming(now, library.prefs.calendar)
                && $0.start.timeIntervalSince(now) < 30 * 86400
            }
            let boost = nextThirty && age >= 1800 ? -60 : 0
            let priority =
              boost + (season == year ? 0 : season < year ? 4 : 8) + (interest ? 0 : 16)
              + (age < 21600 ? 40 : 0)
            jobs.append((league, ["league": id, "season": String(season)], priority))
          }
        }
        if jobs.isEmpty { throw Problem.plan }
      }
      for (league, params, _) in jobs.sorted(by: { $0.2 < $1.2 }).prefix(8) {
        do {
          let data = try await client.get(path, params, key)
          guard let rows = data["response"] as? [Row] else { throw Problem.response }
          if data.obj("paging").str("total").isEmpty == false
            && (Int(data.obj("paging").str("total")) ?? 0) > 1
          {
            batch.issue = .response
          }
          for row in rows {
            if var match = decode(row, league: league, now: now, aliases: aliases) {
              let prefix =
                ["f.w", "f.aw", "f.ww", "r.ww", "r.testw"].contains(league.id)
                ? ".women.team." : ".team."
              match.remoteA = sport.id + prefix + row.obj("teams").obj("home").str("id")
              match.remoteB = sport.id + prefix + row.obj("teams").obj("away").str("id")
              aliases[match.remoteA] = match.a
              aliases[match.remoteB] = match.b
              batch.matches.append(match)
            } else {
              batch.issue = .response
            }
          }
        } catch Problem.plan { batch.issue = .plan }
      }
    } catch { batch.issue = error as? Problem ?? .offline }
    return batch
  }
  func standings(_ client: any Requests, key: String, match: Match) async throws -> [String] {
    let data = try await client.get(
      "standings", ["league": match.sourceLeague, "season": match.season], key)
    let groups =
      sport == .football
      ? data.rows("response").first?.obj("league")["standings"] : data["response"]
    let lines: [[Row]] = groups as? [[Row]] ?? []
    let field = sport == .football ? "rank" : "position"
    return lines.flatMap { $0 }.map { r in
      [r.str(field), r.obj("team").str("name"), r.str("points") + " pts"].joined(separator: "  ")
    }
  }
}
