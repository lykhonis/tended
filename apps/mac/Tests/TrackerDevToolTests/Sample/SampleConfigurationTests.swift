import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerDevTool

@Suite struct SampleConfigurationTests {
  @Test func theValuesAreInTheStoredForm() throws {
    let bytes = try Data(contentsOf: Fixtures.url("sample/config.json"))
    #expect(try Config.encode(Config.decode(bytes)) == bytes)
  }

  @Test func theTextIsWhatTheAppWritesForTheValues() throws {
    let configuration = try SampleConfiguration.read()
    #expect(Config.validate(configuration.document, current: Config.empty).isEmpty)
    let comment = "# yaml-language-server: $schema=./config.schema.json"
    let lines = [comment] + Self.lines(Config.write(configuration.document))
    #expect(configuration.source == lines.map { $0 + "\n" }.joined())
  }

  /// Block style, as far as the sample needs it.
  private static func lines(_ tree: ConfigTree) -> [String] {
    switch tree {
    case .scalar(let text, let quoted, _): [quoted ? "\"\(text)\"" : text]
    case .list(let items, _):
      items.flatMap { item in
        lines(item).enumerated().map { ($0.offset == 0 ? "- " : "  ") + $0.element }
      }
    case .map(let entries, _):
      entries.flatMap { entry in
        switch entry.value {
        case .scalar: ["\(entry.key): " + lines(entry.value).joined()]
        case .list: ["\(entry.key):"] + lines(entry.value)
        case .map: ["\(entry.key):"] + lines(entry.value).map { "  " + $0 }
        }
      }
    }
  }
}
