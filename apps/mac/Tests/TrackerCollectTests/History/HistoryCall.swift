import TrackerCore

/// One call of `opencode api`, as its arguments say it.
struct HistoryCall: Equatable {
  let operation: String
  let parameters: [String: String]

  var sessionID: String? { parameters["sessionID"] }
  var type: String? { parameters["type"] }
  var cursor: String? { parameters["cursor"] }
  var isSessionList: Bool { operation == "session.list" }

  init(operation: String, parameters: [String: String]) {
    self.operation = operation
    self.parameters = parameters
  }

  /// nil for anything but the two operations that read the history.
  init?(_ arguments: [String]) {
    guard arguments.count >= 2, arguments[0] == "api", ["session.list", "session.message.list"].contains(arguments[1])
    else { return nil }
    var parameters: [String: String] = [:]
    var rest = arguments.dropFirst(2)
    while let option = rest.popFirst() {
      guard option == "--param", let parameter = rest.popFirst(), let separator = parameter.firstIndex(of: "=") else {
        return nil
      }
      let name = String(parameter[..<separator])
      guard parameters.updateValue(String(parameter[parameter.index(after: separator)...]), forKey: name) == nil else {
        return nil
      }
    }
    self.init(operation: arguments[1], parameters: parameters)
  }
}

struct NotARead: Error {}
