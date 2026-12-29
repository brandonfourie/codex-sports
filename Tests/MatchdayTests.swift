import XCTest

@testable import Matchday

final class MatchdayTests: XCTestCase {
  let now = Date(timeIntervalSince1970: 1_750_000_000)
  func game(
    _ id: String, _ a: String = "c.sa", _ b: String = "other", _ league: String = "c.int",
    days: Int = 42
  ) -> Match {
    let l = Catalog.base.first { $0.id == league }!
    func item(_ id: String) -> Item {
      Catalog.base.first { $0.id == id } ?? Item(id: id, name: id, sport: l.sport)
    }
    return Match(
      id: id, a: item(a), b: item(b), league: l,
      start: now.addingTimeInterval(Double(days) * 86400), updated: now)
  }
  func testProteas() {
    var db = Library()
    db.prefs.follows = ["c.sa"]
    db.prefs.offset = 30
    var neutral = game("n", "visitor", "c.sa")
    neutral.venue = "Dubai"
    db.merge([
      game("h"), game("a", "other", "c.sa"), neutral, game("w", "c.saw"),
      game("dom", "c.mi", "c.pc", "c.20"), game("int", "NZ"), game("rugby", "r.sa", "NZ", "r.rc"),
      game("football", "f.sa", "NZ", "f.int"),
    ])
    XCTAssertEqual(db.mine.map(\.id), ["a", "h", "n"])
    XCTAssertEqual(db.widget(now, mode: 0).map(\.id), db.mine.map(\.id))
    XCTAssertEqual(Set(db.reminders(now).map(\.game)), ["h", "n", "a"])
    XCTAssertEqual(db.mine.first?.start, now.addingTimeInterval(42 * 86400))
    XCTAssertEqual(Catalog.resolve("Proteas", .cricket)?.id, "c.sa")
    XCTAssertEqual(Catalog.resolve("South Africa", .rugby)?.id, "r.sa")
    XCTAssertNil(Catalog.resolve("South Africa U19", .cricket))
  }
  func testUnion() {
    var db = Library()
    db.merge([game("1"), game("1"), game("2", "nz")])
    for (id, count) in [("c.sa", 1), ("c.int", 2), ("c.int", 1), ("Cricket", 2)] {
      db.prefs.toggle(id)
      XCTAssertEqual(db.mine.count, count)
      XCTAssertTrue(Set(db.mine.map(\.id)).isDisjoint(with: db.ranked(now).map(\.id)))
    }
    db.prefs.excluded = ["c.sa"]
    XCTAssertEqual(db.mine.map(\.id), ["2"])
    db.prefs.follows = []
    db.prefs.saved = ["1"]
    XCTAssertTrue(db.mine.isEmpty)
    db.prefs.overrides["1"] = 30
    XCTAssertEqual(db.reminders(now).map(\.game), ["1"])
  }
  func testRelaunch() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    var db = Library()
    var m = game("1")
    db.merge([m, game("local.2", "nz")])
    try db.save(to: url)
    db = try Library.read(url)
    db.prefs.offline = true
    db.prefs.toggle("c.sa")
    db.prefs.offset = 30
    XCTAssertEqual(db.mine.count, 1)
    XCTAssertEqual(db.reminders(now).first?.when, m.start.addingTimeInterval(-1800))
    XCTAssertTrue(db.reminders(now, allowed: false).isEmpty)
    db.prefs.offline = false
    m.phase = .postponed
    db.merge([m])
    XCTAssertTrue(db.reminders(now).isEmpty)
    m.start.addTimeInterval(86400)
    m.phase = .scheduled
    db.merge([m])
    XCTAssertEqual(db.reminders(now).count, 1)
    m.tbc = true
    db.merge([m])
    XCTAssertTrue(db.reminders(now).isEmpty)
    db.merge([])
    XCTAssertEqual(db.records.count, 2)
  }
  func testTimeAndSpoilers() {
    var p = Prefs()
    let d = ISO8601DateFormatter().date(from: "2026-01-01T23:30:00Z")!
    XCTAssertEqual(p.format(d, "yyyy-MM-dd HH:mm"), "2026-01-02 01:30")
    var test = game("1", days: -3)
    test.phase = .pause
    test.period = "Day 4 · 320/6"
    XCTAssertTrue(test.stale(now.addingTimeInterval(901)))
    XCTAssertEqual(Match.route(test.link), test.id)
    p.spoiler = true
    XCTAssertEqual(test.status(now, p), "Spoilers hidden")
    XCTAssertEqual(Innings.legalBalls("46.3"), 279)
    XCTAssertNil(Innings.legalBalls("4.6"))
  }
  func testDocumentedShapes() throws {
    // Synthetic records following published provider schemas. Never bundled in the app.
    let cricket: Row = [
      "id": "abc", "teams": ["South Africa", "India"], "dateTimeGMT": "2026-07-01T14:00:00",
      "status": "Match not started",
    ]
    let women = Cricket().decode(cricket, series: "India Women tour of South Africa", now: now)
    XCTAssertEqual(women?.a.id, "c.saw")
    for sp in [Sport.rugby, .football] {
      let fixture: Row = ["id": 123, "timestamp": 1_780_000_000, "status": ["short": "FT"]]
      var r: Row = sp == .rugby ? fixture : ["fixture": fixture]
      r["teams"] = [
        "home": ["id": 1, "name": "Italy"], "away": ["id": 2, "name": "South Africa"],
      ]
      r[sp == .rugby ? "scores" : "goals"] = ["home": 0, "away": 2]
      let m = SportsAPI(sport: sp).decode(
        r, league: Catalog.base.first { $0.sport == sp && $0.league }!, now: now)
      XCTAssertEqual(m?.away, "2")
      XCTAssertEqual(m?.b.id, sp == .rugby ? "r.sa" : "f.sa")
    }
    XCTAssertThrowsError(try Envelope.read(Data(), code: 429)) {
      XCTAssertEqual($0 as? Problem, .quota)
    }
    XCTAssertEqual(Envelope.delay("80", now: now), 80)
  }
  func testNoKey() async {
    do {
      _ = try await Transport(.rugby, cellular: false).get("games", [:], "")
      XCTFail()
    } catch { XCTAssertEqual(error as? Problem, .key) }
  }
}

// No real credentials, sockets or provider data. Calls exercise the same sync path as the phone.
private actor ScriptedRequests: Requests {
  var trace = [String]()
  func get(_ path: String, _ query: [String: String], _ key: String) async throws -> Row {
    trace.append(path)
    switch path {
    case "series":
      if query["offset"] == "0" {
        return [
          "data": [["name": "India tour of South Africa 2025", "id": "series"]],
          "info": ["totalRows": 2],
        ]
      }
      return [
        "data": [["name": "South Africa tour of Pakistan 2025", "id": "unavailable"]],
        "info": ["totalRows": 2],
      ]
    case "series_info":
      if query["id"] == "unavailable" { throw Problem.quota }
      let row: Row = [
        "id": "fixture", "dateTimeGMT": "2025-07-28T00:30:00", "status": "Match not started",
        "teams": ["India", "South Africa"],
      ]
      return ["data": ["matchList": [row, row]]]
    default: throw Problem.offline
    }
  }
}
extension MatchdayTests {
  func testPartialPageAndRetry() async {
    var db = Library()
    db.prefs.follows = [Catalog.men]
    db.merge([game("local.1")])
    let fake = ScriptedRequests()
    let result = await Cricket().sync(fake, key: "", library: db, now: now, liveOnly: false)
    db.merge(result.matches)
    let paths = await fake.trace
    XCTAssertTrue(paths.contains("series_info"))
    XCTAssertEqual(result.issue, .quota)
    XCTAssertEqual(db.mine.count, 2)
    XCTAssertEqual(db.records["Cricket.fixture"]?.b.id, Catalog.men)
    let failed = await SportsAPI(sport: .rugby).sync(
      fake, key: "", library: db, now: now, liveOnly: false)
    db.merge(failed.matches)
    XCTAssertEqual(failed.issue, .offline)
    XCTAssertEqual(db.mine.count, 2)
  }
  func testReminderWindowAndPrecedence() {
    var db = Library()
    db.prefs.follows = [Catalog.men]
    db.prefs.offset = 1440
    db.prefs.overrides = ["Cricket": 60, "c.int": 30, Catalog.men: 15, "1": 0]
    db.merge((1...70).map { game(String($0), days: $0) })
    let alerts = db.reminders(now)
    XCTAssertEqual(alerts.count, 60)
    XCTAssertEqual(alerts.first?.when, now.addingTimeInterval(86400))
    XCTAssertEqual(alerts.last?.game, "60")
    XCTAssertEqual(alerts[1].when, now.addingTimeInterval(2 * 86400 - 900))
    db.prefs.quiet = true
    db.prefs.quietStart = 0
    db.prefs.quietEnd = 23
    XCTAssertTrue(db.reminders(now).isEmpty)
    db.prefs.quiet = false
    db.prefs.toggle(Catalog.men)
    XCTAssertEqual(db.reminders(now).map(\.game), ["1"])
    db.prefs.overrides.removeValue(forKey: "1")
    XCTAssertTrue(db.reminders(now).isEmpty)
  }
  func testAmbiguousSquadsAndDuplicateSources() {
    let row: Row = [
      "id": "abc", "teams": ["South Africa", "Ireland"], "date": "2025-07-02", "status": "TBC",
    ]
    let youth = Cricket().decode(row, series: "ICC Under-19 World Cup", now: now)
    XCTAssertNotNil(youth)
    XCTAssertNotEqual(youth?.a.id, Catalog.men)
    XCTAssertEqual(youth?.tbc, true)
    XCTAssertNil(Cricket().decode(row, series: "Unknown", now: now))
    var db = Library()
    db.merge([game("local.1"), game("network")])
    XCTAssertEqual(db.games.map(\.id), ["local.1"])
    XCTAssertEqual(db.records.count, 2)
    let api = SportsAPI(sport: .football)
    XCTAssertNil(
      api.competition(["league": ["name": "Premier League"], "country": ["name": "Malta"]]))
    XCTAssertEqual(
      api.competition(["league": ["name": "Premier League"], "country": ["name": "England"]])?.id,
      "f.epl")
  }
}

extension MatchdayTests {
  func testReconcileAndColdLink() throws {
    var db = Library()
    var match = game("Cricket.56")
    db.prefs.offset = 30
    db.prefs.follows = [Catalog.men]
    db.merge([match])
    let pending = db.reminders(now)
    XCTAssertTrue(ReminderChanges(pending: pending, desired: pending).schedule.isEmpty)
    match.start.addTimeInterval(7200)
    db.merge([match])
    let changed = ReminderChanges(pending: pending, desired: db.reminders(now))
    XCTAssertEqual(changed.schedule.first?.id, pending.first?.id)
    XCTAssertEqual(changed.schedule.first?.when, pending.first?.when.addingTimeInterval(7200))
    let restored = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(db))
    XCTAssertEqual(restored.records[try XCTUnwrap(Match.route(match.link))], match)
    match.phase = .postponed
    db.merge([match])
    let cancelled = ReminderChanges(pending: changed.schedule, desired: db.reminders(now))
    XCTAssertEqual(cancelled.remove, ["kick.Cricket.56"])
    XCTAssertTrue(cancelled.schedule.isEmpty)
    XCTAssertTrue(
      ReminderChanges(pending: pending, desired: db.reminders(now, allowed: false)).schedule.isEmpty
    )
  }
}
