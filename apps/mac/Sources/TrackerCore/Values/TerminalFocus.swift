/// Whether the terminal of a view has focus. `unknown` counts as not focused.
public enum TerminalFocus: String, Sendable, Codable {
  case focused, notFocused, unknown
}
