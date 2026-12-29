import BackgroundTasks
import SwiftUI
import UserNotifications

@MainActor final class Store: ObservableObject {
  static let shared = Store()
  @Published var library: Library
  @Published var detail: String?
  @Published var message: String?
  @Published var report = [Sport: String]()
  @Published var permission = "Not requested"
  @Published var busy = false
  @Published var tab: Int
  let alarms = Alarms()
  let file: URL
  private var clients = [Sport: Transport]()
  private var generation = 0
  var p: Prefs { library.prefs }
  var items: [Item] { Catalog.items(library.games) }
  var bytes: String {
    ByteCountFormatter.string(
      fromByteCount: Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0),
      countStyle: .file)
  }
  init() {
    var dir = URL.applicationSupportDirectory.appendingPathComponent("Local", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = true
    try? dir.setResourceValues(flags)
    file = dir.appendingPathComponent("library.json")
    let loaded = try? Library.read(file)
    let value = loaded ?? Library()
    library = value
    tab = value.prefs.tab
    if loaded == nil && FileManager.default.fileExists(atPath: file.path) {
      message = "Local data could not be opened. A recovery copy was kept."
      try? FileManager.default.copyItem(at: file, to: dir.appendingPathComponent("recovery.json"))
    }
  }
  func commit() {
    do { try library.save(to: file) } catch { message = "Could not save to this device." }
    alarms.reconcile(library)
    #if FULL
      publish()
    #endif
  }
  func change(_ body: (inout Prefs) -> Void) {
    let old = p
    body(&library.prefs)
    if old.offline != p.offline || old.cellular != p.cellular { cancel() }
    if old.spoiler != p.spoiler || old.revealed != p.revealed || !p.events {
      alarms.center.removeAllDeliveredNotifications()
    }
    commit()
  }
  func binding<T>(_ path: WritableKeyPath<Prefs, T>) -> Binding<T> {
    Binding(get: { self.p[keyPath: path] }, set: { v in self.change { $0[keyPath: path] = v } })
  }
  func follow(_ id: String) {
    change { $0.toggle(id) }
    if p.haptics { UISelectionFeedbackGenerator().selectionChanged() }
  }
  func cancel() {
    generation += 1
    busy = false
    for client in clients.values { Task { await client.stop() } }
    clients.removeAll()
  }
  func client(_ s: Sport) -> Transport {
    if let c = clients[s] { return c }
    let c = Transport(s, cellular: p.cellular)
    clients[s] = c
    return c
  }
  func provider(_ s: Sport) -> any ScheduleProvider {
    if s == .cricket { return Cricket() }
    return SportsAPI(sport: s)
  }
  func test(_ s: Sport) async {
    guard !p.offline else {
      report[s] = "Offline mode"
      return
    }
    guard let key = Vault.read(s) else {
      report[s] = "No key"
      return
    }
    report[s] = "Checking…"
    do {
      try await provider(s).test(client(s), key: key)
      report[s] = "Connected"
    } catch { report[s] = (error as? Problem)?.rawValue ?? "Unavailable" }
  }
  func refresh(live: Bool = false, force: Bool = false) async {
    guard !busy, !p.offline else { return }
    let version = generation
    busy = true
    defer { if generation == version { busy = false } }
    let snapshot = library
    let now = Date()
    await withTaskGroup(of: (Sport, Batch).self) { group in
      for sport in Sport.allCases {
        guard let key = Vault.read(sport) else {
          report[sport] = "No key"
          continue
        }
        if live
          && !snapshot.games.contains(where: {
            $0.sport == sport && !$0.manual
              && ($0.phase.running
                || ($0.phase == .scheduled && !$0.tbc
                  && abs($0.start.timeIntervalSince(now)) < 7200))
          })
        {
          continue
        }
        if !live && !force, let last = snapshot.synced[sport.id], now.timeIntervalSince(last) < 1800
        {
          continue
        }
        let source = provider(sport)
        let connection = client(sport)
        group.addTask {
          (
            sport,
            await source.sync(connection, key: key, library: snapshot, now: now, liveOnly: live)
          )
        }
      }
      for await (sport, batch) in group {
        guard version == generation, !Task.isCancelled else {
          group.cancelAll()
          return
        }
        for m in batch.matches { alarms.event(m, previous: library.records[m.id], prefs: p) }
        if !batch.matches.isEmpty {
          library.merge(batch.matches)
          if !live && batch.issue == nil { library.synced[sport.id] = now }
          commit()
        }
        report[sport] =
          batch.issue?.rawValue
          ?? (batch.matches.isEmpty
            ? "No fixtures returned" : "\(batch.matches.count) fixtures received")
      }
    }
    await alarms.flush()
  }
  func enrich(_ m: Match) async {
    guard !p.offline, !m.manual, m.sport != .cricket, !m.sourceLeague.isEmpty,
      let key = Vault.read(m.sport)
    else { return }
    let version = generation
    let api = SportsAPI(sport: m.sport)
    let connection = client(m.sport)
    do {
      if m.sport == .football && m.timeline.isEmpty {
        let data = try await connection.get("fixtures", ["id": String(m.id.dropFirst(9))], key)
        if let row = data.rows("response").first,
          let match = api.decode(row, league: m.league, now: Date()), version == generation,
          match.id == m.id
        {
          library.records[m.id]?.timeline = match.timeline
          library.records[m.id]?.lineup = match.lineup
          commit()
        }
      }
      if m.table.isEmpty {
        let table = try await api.standings(connection, key: key, match: m)
        guard version == generation else { return }
        if !table.isEmpty {
          library.records[m.id]?.table = table
          commit()
        }
      }
    } catch { report[m.sport] = (error as? Problem)?.rawValue ?? "Details unavailable" }
  }
  func permissions(request: Bool = false) async {
    if request {
      _ = try? await alarms.center.requestAuthorization(options: [.alert, .sound, .badge])
    }
    let status = await alarms.center.notificationSettings().authorizationStatus
    permission = status == .authorized ? "Allowed" : status == .denied ? "Denied" : "Not requested"
    alarms.reconcile(library)
  }
  func testAlert() async {
    await permissions(request: true)
    guard permission == "Allowed" else {
      message = "Enable alerts in iPhone Settings."
      return
    }
    let c = UNMutableNotificationContent()
    c.title = "Matchday"
    c.body = "Test reminder"
    c.sound = .default
    try? await alarms.center.add(
      UNNotificationRequest(
        identifier: "test", content: c,
        trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
  }
  var canRefresh: Bool {
    p.background && !p.offline && !ProcessInfo.processInfo.isLowPowerModeEnabled
      && UIApplication.shared.backgroundRefreshStatus == .available
  }
  func scheduleBackground() {
    BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Delegate.refreshID)
    guard canRefresh else { return }
    let req = BGAppRefreshTaskRequest(identifier: Delegate.refreshID)
    req.earliestBeginDate = Date().addingTimeInterval(3600)
    try? BGTaskScheduler.shared.submit(req)
  }
  func clear(all: Bool) {
    cancel()
    if all {
      for s in Sport.allCases { if !Vault.write(s, "") { message = "Key removal failed" } }
      library = Library()
      tab = 0
      alarms.center.removeAllPendingNotificationRequests()
      alarms.center.removeAllDeliveredNotifications()
    } else {
      library.records = library.records.filter { $0.value.manual }
      library.synced = [:]
    }
    report = [:]
    commit()
  }
}
