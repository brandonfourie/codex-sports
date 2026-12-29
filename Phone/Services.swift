import BackgroundTasks
import Security
import SwiftUI
import UserNotifications

#if FULL
  import WidgetKit
  import ActivityKit
#endif

enum Vault {
  static func query(_ sport: Sport) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: Bundle.main.bundleIdentifier!,
      kSecAttrAccount as String: sport.id, kSecAttrSynchronizable as String: false,
    ]
  }
  static func read(_ sport: Sport) -> String? {
    var q = query(sport)
    q[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data
    else { return nil }
    return String(data: data, encoding: .utf8)
  }
  static func write(_ sport: Sport, _ value: String) -> Bool {
    let q = query(sport) as CFDictionary
    if value.isEmpty {
      let status = SecItemDelete(q)
      return status == errSecSuccess || status == errSecItemNotFound
    }
    let attrs: [String: Any] = [
      kSecValueData as String: Data(value.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    if SecItemUpdate(q, attrs as CFDictionary) == errSecItemNotFound {
      return SecItemAdd(query(sport).merging(attrs) { $1 } as CFDictionary, nil) == errSecSuccess
    }
    return read(sport) == value
  }
}

final class Delegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
  static let refreshID = "com.brandonfourie.matchday.refresh"
  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshID, using: .main) { task in
      let job = Task { @MainActor in
        let store = Store.shared
        store.scheduleBackground()
        if store.canRefresh { await store.refresh() }
        task.setTaskCompleted(success: !Task.isCancelled && store.canRefresh)
      }
      task.expirationHandler = {
        job.cancel()
        Task { @MainActor in Store.shared.cancel() }
      }
    }
    return true
  }
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if let id = response.notification.request.content.userInfo["game"] as? String {
      Task { @MainActor in Store.shared.detail = id }
    }
    completionHandler()
  }
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) { completionHandler([.banner, .sound]) }
}

@MainActor final class Alarms {
  let center = UNUserNotificationCenter.current()
  private var pending: Task<Void, Never>?
  func reconcile(_ library: Library) {
    let previous = pending
    previous?.cancel()
    pending = Task {
      await previous?.value
      let allowed = await center.notificationSettings().authorizationStatus == .authorized
      let desired = library.reminders(Date(), allowed: allowed)
      let old = await center.pendingNotificationRequests()
      guard !Task.isCancelled else { return }
      let pending = old.map { request in
        Alert(
          id: request.identifier,
          when: (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            ?? .distantPast, game: request.content.userInfo["game"] as? String ?? "",
          text: request.content.body)
      }
      let changes = ReminderChanges(pending: pending, desired: desired)
      center.removePendingNotificationRequests(withIdentifiers: changes.remove)
      for a in changes.schedule {
        if Task.isCancelled { return }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        let dc = c.dateComponents(
          [.year, .month, .day, .hour, .minute, .second, .timeZone], from: a.when)
        let trigger = UNCalendarNotificationTrigger(dateMatching: dc, repeats: false)
        let content = UNMutableNotificationContent()
        content.title = "Match reminder"
        content.body = a.text
        content.sound = .default
        content.userInfo = ["game": a.game]
        try? await center.add(
          UNNotificationRequest(identifier: a.id, content: content, trigger: trigger))
      }
    }
  }
  func flush() async { await pending?.value }
  func event(_ m: Match, previous: Match?, prefs: Prefs) {
    guard prefs.events, prefs.accepts(m), !prefs.hidden(m), !prefs.silence(Date()),
      let old = previous,
      m.updated.timeIntervalSince(old.updated) < 300, old.phase.running,
      Date().timeIntervalSince(m.updated) < 120
    else { return }
    let result = m.phase == .final
    let wicket = (m.innings.last?.wickets ?? 0) > (old.innings.last?.wickets ?? 0)
    let change =
      m.sport != .cricket && m.home != nil && old.home != nil
      && (m.home != old.home || m.away != old.away)
    guard result || wicket || change else { return }
    let c = UNMutableNotificationContent()
    c.title = m.title
    c.userInfo = ["game": m.id]
    c.sound = .default
    c.body =
      (result ? "Result" : wicket ? "Wicket" : "Score update") + " · "
      + [m.home, m.away].compactMap { $0 }.joined(separator: " – ")
    center.add(
      UNNotificationRequest(identifier: "event." + m.id, content: c, trigger: nil),
      withCompletionHandler: nil)
  }
}

#if FULL
  extension Store {
    func card(_ m: Match) -> Card {
      let hidden = p.hidden(m)
      let score = hidden ? "" : [m.home, m.away].compactMap { $0 }.joined(separator: " – ")
      let detail = p.format(m.start, "EEE d MMM") + " · " + m.status(Date(), p)
      return Card(
        id: m.id, home: m.a.name, away: m.b.name, detail: detail, score: score, stamp: m.updated,
        start: m.start, live: m.phase.running)
    }
    func publish() {
      if let url = Snapshot.url {
        let lists: [[Card]] = (0...2).map { mode in
          var list = library.widget(Date(), mode: mode).prefix(p.widgetCount).map(card)
          if mode == 1, let tomorrow = p.calendar.date(byAdding: .day, value: 1, to: Date()) {
            let upcoming = library.widget(tomorrow, mode: 1).filter {
              !$0.phase.running && p.calendar.isDate($0.start, inSameDayAs: tomorrow)
            }
            list += upcoming.prefix(p.widgetCount).map(card)
          }
          return list
        }
        let snapshot = Snapshot(lists: lists, zone: p.tz.identifier, day: Date())
        if let data = try? JSONEncoder().encode(snapshot) {
          do {
            try data.write(
              to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var file = url
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try file.setResourceValues(flags)
          } catch { try? FileManager.default.removeItem(at: url) }
        }
        WidgetCenter.shared.reloadAllTimelines()
      }
      for activity in Activity<Tracking>.activities {
        let game = library.records[activity.attributes.game]
        let stop =
          !p.activities || game == nil || game?.phase.finished == true || game?.phase == .postponed
        let content = game.map { activityContent($0) }
        Task {
          if stop {
            await activity.end(content, dismissalPolicy: .immediate)
          } else if let content {
            await activity.update(content)
          }
        }
      }
    }
    func activityContent(_ m: Match) -> ActivityContent<Tracking.ContentState> {
      ActivityContent(state: .init(card: card(m)), staleDate: m.updated.addingTimeInterval(900))
    }
    func tracks(_ m: Match) -> Bool {
      Activity<Tracking>.activities.contains { $0.attributes.game == m.id }
    }
    func track(_ m: Match) {
      if let current = Activity<Tracking>.activities.first(where: { $0.attributes.game == m.id }) {
        Task {
          await current.end(nil, dismissalPolicy: .immediate)
          objectWillChange.send()
        }
      } else {
        do {
          _ = try Activity.request(
            attributes: Tracking(game: m.id), content: activityContent(m), pushType: nil)
          objectWillChange.send()
        } catch { message = "Live Activities unavailable. Check system settings." }
      }
    }
  }
#endif
