enum TerminalRow {
  static let parts = ["iTerm", "Ghostty"].map { name in
    PartResult(
      name: name, outcome: .skipped,
      seen: "Not started, because a terminal cannot be started apart from your own windows and settings")
  }
}
