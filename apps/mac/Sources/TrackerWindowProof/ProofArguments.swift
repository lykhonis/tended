struct ProofArguments {
  static let usage =
    "TrackerWindowProof --output <folder> --results <file> --build <time> --identifier <bundle identifier> "
    + "[--signed-by <name> --certificate <hash>] [--rows <numbers>] [--dry]"

  private enum Option: String {
    case output = "--output"
    case results = "--results"
    case build = "--build"
    case identifier = "--identifier"
    case signedBy = "--signed-by"
    case certificate = "--certificate"
    case rows = "--rows"
  }

  private static let dry = "--dry"

  let rows: Set<ProofRow>
  let isDry: Bool
  let output: String
  let results: String
  let bundle: SignedBundle
}

extension ProofArguments {
  init?(_ arguments: [String]) {
    var values: [Option: String] = [:]
    var isDry = false
    var rest = arguments[...]
    while let name = rest.popFirst() {
      if name == Self.dry, !isDry {
        isDry = true
      } else {
        guard let option = Option(rawValue: name), let value = rest.popFirst(),
          values.updateValue(value, forKey: option) == nil
        else { return nil }
      }
    }
    guard let output = values[.output], let results = values[.results], let build = values[.build],
      let identifier = values[.identifier], let rows = Self.rows(values[.rows]),
      (values[.signedBy] == nil) == (values[.certificate] == nil)
    else { return nil }
    let certificate = values[.signedBy].flatMap { name in
      values[.certificate].map { Certificate(name: name, hash: $0) }
    }
    self.init(
      rows: rows, isDry: isDry, output: output, results: results,
      bundle: SignedBundle(build: build, identifier: identifier, certificate: certificate))
  }

  private static func rows(_ list: String?) -> Set<ProofRow>? {
    guard let list else { return Set(ProofRow.allCases) }
    let numbers = list.split(separator: ",", omittingEmptySubsequences: false)
    let rows = numbers.compactMap { Int($0).flatMap(ProofRow.init) }
    return rows.count == numbers.count ? Set(rows) : nil
  }
}
