import Foundation
import Testing
import TrackerTestSupport

@Suite struct LookRuleTests {
  @Test func noViewImitatesGlassOrFixesTheSizeOfAText() throws {
    for file in try sourceFiles() {
      let names = forbiddenNames(in: try String(contentsOf: file, encoding: .utf8))
      #expect(names.isEmpty, "\(file.lastPathComponent)")
    }
  }

  @Test func coloursAsNumbersAndGradientsAreOnlyInTheFilesForThem() throws {
    for file in try sourceFiles() where !holdsColours(file) {
      let names = colourNames(in: try String(contentsOf: file, encoding: .utf8))
      #expect(names.isEmpty, "\(file.lastPathComponent)")
    }
  }

  @Test(arguments: [
    ("let view = NSVisualEffectView()", ["NSVisualEffectView"]),
    (".font(.system(size: 12))", [".system(size:"]),
    ("Font.system(\n  size: 12)", [".system(size:"]),
    ("// NSVisualEffectView", []),
    ("/* .system(size: 12)\n */ let one = 1", []),
    (".font(.system(.title2, design: .serif))", []),
    (".glassEffect(.regular)", []),
    (".background(Material.thin)", []),
    ("Text(hours).monospacedDigit()", []),
  ])
  func findsWhatIsForbiddenEverywhere(source: String, names: [String]) {
    #expect(forbiddenNames(in: source) == names)
  }

  @Test(arguments: [
    ("Color(red: 1, green: 0, blue: 0)", ["Color(red:"]),
    ("Color(hue: 1, saturation: 0, brightness: 0)", ["Color(hue:"]),
    ("Color(\n  white: 0.5)", ["Color(white:"]),
    ("NSColor(red: 1, green: 0, blue: 0, alpha: 1)", ["NSColor(red:"]),
    ("NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)", ["NSColor(srgbRed:"]),
    ("NSColor(white: 1, alpha: 1)", ["NSColor(white:"]),
    ("NSColor(calibratedWhite: 1, alpha: 1)", ["NSColor(calibratedWhite:"]),
    ("NSColor(deviceHue: 1, saturation: 0, brightness: 0, alpha: 1)", ["NSColor(deviceHue:"]),
    ("NSColor(deviceCyan: 1, magenta: 0, yellow: 0, black: 0, alpha: 1)", ["NSColor(deviceCyan:"]),
    ("NSColor(colorSpace: .sRGB, components: parts, count: 4)", ["NSColor(colorSpace:"]),
    ("LinearGradient(colors: [], startPoint: .top, endPoint: .bottom)", ["LinearGradient("]),
    ("Gradient(colors: [])", ["Gradient("]),
    ("Color(red: 1, green: 0, blue: 0); MeshGradient(width: 2)", ["Color(red:", "MeshGradient("]),
    ("let one = 1 // Color(red: 1, green: 0, blue: 0)", []),
    ("NSColor(name: nil) { _ in .black }", []),
    ("Color(nsColor: .black)", []),
    ("func wash() -> RadialGradient {", []),
    (".glassEffect(.regular)", []),
    (".background(Material.thin)", []),
    ("Text(hours).monospacedDigit()", []),
  ])
  func findsColoursAsNumbersAndGradients(source: String, names: [String]) {
    #expect(colourNames(in: source) == names)
  }

  private func forbiddenNames(in source: String) -> [String] {
    names(#/NSVisualEffectView|\.system\(\s*size:/#, in: source)
  }

  private func colourNames(in source: String) -> [String] {
    names(
      #/
      \bColor\(\s*(?:red|hue|white):
      | \bNSColor\(\s*(?:\w*(?i:red|white|hue|cyan)|colorSpace):
      | \w*Gradient\(
      /#, in: source)
  }

  private func names(_ pattern: Regex<Substring>, in source: String) -> [String] {
    source.replacing(#/(?s)//[^\n]*|/\*.*?\*//#, with: "").matches(of: pattern)
      .map { $0.output.filter { !$0.isWhitespace } }
  }

  private func holdsColours(_ file: URL) -> Bool {
    file.path.hasSuffix("/Shell/Palette.swift") || file.lastPathComponent.hasSuffix("Look.swift")
  }

  private func sourceFiles() throws -> [URL] {
    let sources = Repository.macApp.appending(path: "Sources/TrackerApp")
    let files = try FileManager.default.subpathsOfDirectory(atPath: sources.path)
      .filter { $0.hasSuffix(".swift") }
      .map { sources.appending(path: $0) }
    try #require(!files.isEmpty, "no source file under \(sources.path)")
    return files
  }
}
