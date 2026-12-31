public enum InventedEnd: String, Sendable { case finished, failed }

public enum ImporterChoice: Sendable, Equatable {
  case real
  case invented(InventedEnd)

  public static func choose(isDebugBuild: Bool, sandbox: String?, invented: String?) -> ImporterChoice {
    guard isDebugBuild, let sandbox, !sandbox.isEmpty, let end = invented.flatMap(InventedEnd.init) else {
      return .real
    }
    return .invented(end)
  }
}
