struct ProofPage: Equatable {
  enum Behaviour: Equatable {
    case plain, slow, changesTitle
    case changesAddress(to: String)
  }

  static let port: UInt16 = 47613

  let host: String
  let path: String
  var query: String?
  let titles: [String]
  var behaviour = Behaviour.plain

  var target: String { path + (query.map { "?\($0)" } ?? "") }
  var address: String { "http://\(host):\(Self.port)\(target)" }
  var source: String { "view-source:\(address)" }
  var isSlow: Bool { behaviour == .slow }
}

enum ProofPages {
  static let allowedHost = "allowed.localhost"
  static let excludedHost = "excluded.localhost"
  static let privateHost = "private.localhost"
  static let forbiddenWord = "tended-proof-forbidden"
  static let queryMark = "sample-mark-7341"
  static let accessibilityModes = "chrome://accessibility/"
  static let empty = ["about:blank", "chrome://newtab/", "chrome://new-tab-page/"]

  static let start = ProofPage(host: allowedHost, path: "/start", titles: ["Tended proof start"])
  static let first = ProofPage(host: allowedHost, path: "/first", titles: ["Tended proof first"])
  static let second = ProofPage(host: allowedHost, path: "/second", titles: ["Tended proof second"])
  static let slow = ProofPage(host: allowedHost, path: "/slow", titles: ["Tended proof slow"], behaviour: .slow)
  static let untitled = ProofPage(host: allowedHost, path: "/untitled", query: "mark=\(queryMark)", titles: [])
  static let same = ProofPage(
    host: allowedHost, path: "/same", titles: ["Tended proof same"], behaviour: .changesAddress(to: sameLater.path))
  static let sameLater = ProofPage(host: allowedHost, path: "/same/later", titles: ["Tended proof same"])
  static let changing = ProofPage(
    host: allowedHost, path: "/changing", titles: (1...5).map { "Tended proof changing \($0)" },
    behaviour: .changesTitle)
  static let excluded = ProofPage(
    host: excludedHost, path: "/\(forbiddenWord)/excluded", titles: ["Tended proof \(forbiddenWord) excluded"])
  static let excludedSlow = ProofPage(
    host: excludedHost, path: "/\(forbiddenWord)/slow", titles: ["Tended proof \(forbiddenWord) slow"],
    behaviour: .slow)
  static let hidden = ProofPage(
    host: privateHost, path: "/\(forbiddenWord)/hidden", titles: ["Tended proof \(forbiddenWord) hidden"])

  static let all = [
    start, first, second, slow, untitled, same, sameLater, changing, excluded, excludedSlow, hidden,
  ]
}
