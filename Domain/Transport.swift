import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif
typealias Row = [String: Any]
extension Dictionary where Key == String, Value == Any {
  func obj(_ k: String) -> Row { self[k] as? Row ?? [:] }
  func rows(_ k: String) -> [Row] { self[k] as? [Row] ?? [] }
  func str(_ k: String) -> String {
    self[k] as? String ?? (self[k] as? NSNumber)?.stringValue ?? ""
  }
}
enum Problem: String, Error {
  case key = "Check your personal key"
  case quota = "Request limit reached. Try later."
  case response = "Incomplete or unsupported response"
  case plan = "Access restricted or season unavailable"
  case offline = "Offline or service unavailable"
  case cooldown = "Waiting before retry"
}
struct Envelope {
  static func read(_ data: Data, code: Int) throws -> Row {
    if code == 429 { throw Problem.quota }
    if code == 401 || code == 403 { throw Problem.key }
    guard (200..<300).contains(code),
      let root = try? JSONSerialization.jsonObject(with: data) as? Row
    else { throw Problem.response }
    let errors = root.obj("errors")
    if !errors.isEmpty || !(root["errors"] as? [String] ?? []).isEmpty
      || root.str("status") == "failure"
    {
      let message = (String(describing: errors) + root.str("reason")).lowercased()
      if ["limit", "quota", "rate", "hits"].contains(where: message.contains) {
        throw Problem.quota
      }
      if message.contains("key") { throw Problem.key }
      throw Problem.plan
    }
    guard root["response"] != nil || root.str("status") == "success" else { throw Problem.response }
    return root
  }
  static func delay(_ value: String?, now: Date) -> TimeInterval? {
    guard let value else { return nil }
    if let secs = Double(value) { return secs }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
    return f.date(from: value)?.timeIntervalSince(now)
  }
}
private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
// One transport per sport. The ledger deliberately contains no URLs or keys.
protocol Requests {
  func get(_ path: String, _ query: [String: String], _ key: String) async throws -> Row
}
actor Transport: Requests {
  let sport: Sport
  private let session: URLSession
  private var calls = [String: Task<Data, Error>]()
  private var next = Date.distantPast, failures = 0
  private var history: [Double]
  private var active = true
  private var ledger: String { "budget." + sport.id }
  init(_ sport: Sport, cellular: Bool) {
    self.sport = sport
    let config = URLSessionConfiguration.ephemeral
    config.allowsCellularAccess = cellular
    config.urlCache = nil
    config.httpCookieStorage = nil
    config.timeoutIntervalForRequest = 15
    session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    history = UserDefaults.standard.array(forKey: "budget." + sport.id) as? [Double] ?? []
    next = UserDefaults.standard.object(forKey: "retry." + sport.id) as? Date ?? .distantPast
  }
  func stop() {
    active = false
    calls.values.forEach { $0.cancel() }
    session.invalidateAndCancel()
  }
  func get(_ path: String, _ query: [String: String], _ key: String) async throws -> Row {
    guard active, !Task.isCancelled else { throw CancellationError() }
    guard !key.isEmpty else { throw Problem.key }
    let token = path + query.keys.sorted().map { "|" + $0 + "=" + query[$0]! }.joined()
    if let existing = calls[token] { return try Envelope.read(await existing.value, code: 200) }
    guard next <= Date() else { throw Problem.cooldown }
    let now = Date().timeIntervalSince1970
    history.removeAll { now - $0 >= 86400 }
    guard history.count < 98 else { throw Problem.quota }
    if let last = history.last, now - last < 1.1 {
      try await Task.sleep(nanoseconds: 1_100_000_000)
    }
    guard active, !Task.isCancelled, next <= Date() else { throw Problem.cooldown }
    if let existing = calls[token] { return try Envelope.read(await existing.value, code: 200) }
    guard history.count < 98, history.filter({ now - $0 < 60 }).count < 9 else {
      throw Problem.quota
    }
    history.append(Date().timeIntervalSince1970)
    UserDefaults.standard.set(history, forKey: ledger)
    let hosts: [Sport: String] = [
      .cricket: "api.cricapi.com/v1/", .rugby: "v1.rugby.api-sports.io/",
      .football: "v3.football.api-sports.io/",
    ]
    var url = URLComponents(string: "https://" + hosts[sport]! + path)!
    var params = query
    if sport == .cricket { params["apikey"] = key }
    url.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
    guard let address = url.url else { throw Problem.response }
    var request = URLRequest(url: address)
    if sport != .cricket { request.setValue(key, forHTTPHeaderField: "x-apisports-key") }
    let task = Task<Data, Error> {
      do {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Problem.response }
        if let delay = Envelope.delay(http.value(forHTTPHeaderField: "Retry-After"), now: Date()) {
          next = Date().addingTimeInterval(max(0, delay))
        }
        _ = try Envelope.read(data, code: http.statusCode)
        failures = 0
        return data
      } catch {
        if !Task.isCancelled {
          failures += 1
          if (error as? Problem) != .plan {
            next = max(next, Date().addingTimeInterval(min(3600, 30 * pow(2, Double(failures)))))
            UserDefaults.standard.set(next, forKey: "retry." + sport.id)
          }
        }
        throw error as? Problem ?? Problem.offline
      }
    }
    calls[token] = task
    defer { calls[token] = nil }
    return try Envelope.read(await task.value, code: 200)
  }
}
struct Batch {
  var matches = [Match]()
  var issue: Problem?
}
protocol ScheduleProvider {
  var sport: Sport { get }
  func sync(_ client: any Requests, key: String, library: Library, now: Date, liveOnly: Bool) async
    -> Batch
  func test(_ client: any Requests, key: String) async throws
}
