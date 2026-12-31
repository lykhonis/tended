struct ResultsTable {
  let bundle: SignedBundle
  let signature: CodeSignature
  let stillOpen: String?
  let results: [RowResult]

  var text: String {
    let rows = results.map { result in
      let cells = [String(result.row.rawValue), result.row.assumption, result.outcome.rawValue, result.seen]
      return "| \(cells.map(Self.cell).joined(separator: " | ")) |\n"
    }
    return """
      # Window proof

      Build: \(bundle.build)
      Signed: \(bundle.certificate?.name ?? "ad hoc")
      Hardened runtime: \(signature.isHardened ? "yes" : "no")
      Rows: \(results.count)\(stillOpen.map { "\nStill open from an earlier run: \($0)" } ?? "")

      | # | Assumption | Result | Seen |
      | --- | --- | --- | --- |

      """ + rows.joined()
  }

  private static func cell(_ text: String) -> String {
    text.split(whereSeparator: \.isNewline).joined(separator: " ")
      .replacing("\\", with: "\\\\").replacing("|", with: "\\|")
  }
}
