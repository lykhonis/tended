/// The file that opencode reads as the skill.
struct SkillText {
  static let fileName = "SKILL.md"
  private static let fence = "---"

  let productName: String
  let body: String

  private var nameLine: String { "name: \(productName) configuration" }

  var text: String {
    """
    \(Self.fence)
    \(nameLine)
    description: "Read or change the \(productName) time tracking configuration: \
    clients, projects, folder rules, rates and limits."
    \(Self.fence)
    \(body)
    """
  }

  /// Whether the front matter of `text` has our name. The description and the body can be older ones.
  func isNamed(in text: String) -> Bool {
    let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    guard lines.first == Self.fence[...], let end = lines.dropFirst().firstIndex(of: Self.fence[...]) else {
      return false
    }
    return lines[..<end].contains(nameLine[...])
  }
}
