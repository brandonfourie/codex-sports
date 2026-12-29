#if FULL
  import Foundation
  import ActivityKit
  struct Card: Codable, Hashable, Identifiable {
    var id: String
    var home: String
    var away: String
    var detail: String
    var score: String
    var stamp: Date
    var start: Date
    var live: Bool
    var link: URL { URL(string: "matchday://game/" + id)! }
  }
  struct Tracking: ActivityAttributes {
    var game: String
    struct ContentState: Codable, Hashable { var card: Card }
  }
  struct Snapshot: Codable {
    var lists: [[Card]]
    var zone: String
    var day: Date
    static var url: URL? {
      guard let name = Bundle.main.object(forInfoDictionaryKey: "MatchGroup") as? String else {
        return nil
      }
      return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: name)?
        .appendingPathComponent("agenda.json")
    }
  }
#endif
