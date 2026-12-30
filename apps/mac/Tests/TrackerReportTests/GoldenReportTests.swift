import Foundation
import Testing
import TrackerCore
import TrackerReport
import TrackerTestSupport

/// The files were written by hand from the lines of the fixture days, which were calculated by hand too, and not taken
/// from the output. The totals: 0.5 + 1 = 1.5 h and 22.75 + 82.75 = 105.50 EUR across midnight; 0.06 + 0.22 + 0.72 = 1 h
/// and 2 + 7.33 + 24 = 33.33 EUR of shared agent time; 0.25 h and 25 EUR of seven projects; 89 + 36 = 125 and 21.60 + 8.40
/// = 30 EUR on three lines; 22.50 + 22.50 = 45 EUR of client A and 136 EUR of client B in the shared repository; 2520 +
/// 1080 = 3600 JPY; 112.50 EUR and 155 USD, never added. No file tells of estimated or unassigned time.
@Suite struct GoldenReportTests {
  struct Report: CustomTestStringConvertible {
    let day: String
    let client: String
    let start: LocalDay
    let end: LocalDay
    let locales: [String]

    init(
      _ day: String, _ client: String, _ start: LocalDay = "2026-01-05", to end: LocalDay? = nil, german: Bool = false
    ) {
      (self.day, self.client, self.start) = (day, client, start)
      self.end = end ?? start
      locales = german ? ["en_US", "de_DE"] : ["en_US"]
    }

    var testDescription: String { "\(day) \(client)" }
    var files: [String] { ["\(day).\(client).csv"] + locales.map { "\(day).\(client).\($0).md" } }
  }

  private static let reports = [
    Report("across-midnight", "client-a", "2026-01-06"),
    Report("app-not-running", "client-a", german: true),
    Report("currency-change", "client-a", "2026-01-04", to: "2026-01-07", german: true),
    Report("cut-runs", "client-b"),
    Report("presence-example", "client-a", german: true),
    Report("seven-projects", "client-a"),
    Report("shared-agent-time", "client-a"),
    Report("shared-agent-time", "client-b"),
    Report("shared-repository-pinned", "client-a"),
    Report("shared-repository-pinned", "client-b"),
    Report("shared-repository-session-range", "client-b"),
    Report("shared-repository-time-range", "client-b"),
    Report("three-lines", "client-a"),
  ]
  private static let twoWeeks = ["two-weeks.csv", "two-weeks.de_DE.md", "two-weeks.en_US.md"]

  private func golden(_ file: String) throws -> String {
    try String(contentsOf: Fixtures.url("reports/\(file)"), encoding: .utf8)
  }

  private func format(of file: String) throws -> ReportFormat {
    let parts = file.split(separator: ".")
    guard parts.last == "md" else { return .csv }
    return .markdown(Locale(identifier: String(try #require(parts.dropLast().last))))
  }

  private func expectGolden(_ file: String, _ report: ReportInput) throws {
    let text = String(decoding: ReportRenderer.render(report, format: try format(of: file)), as: UTF8.self)
    // By scalar, because two texts that look the same are equal otherwise.
    #expect(try Array(text.unicodeScalars) == Array(golden(file).unicodeScalars), "\(file)\n\(text)")
  }

  @Test(arguments: reports)
  func aFixtureDayGivesItsReport(report: Report) throws {
    let calculation = try MemoryCalculation(day: report.day)
    let made = try ReportService(calculation: calculation, snapshots: MemorySnapshots())
      .report(clientID: report.client, startDay: report.start, endDay: report.end, now: calculation.now)
    for file in report.files { try expectGolden(file, made.content) }
  }

  @Test(arguments: twoWeeks)
  func aReportWithAllThereIsToShow(file: String) throws {
    try expectGolden(file, SampleReport.twoWeeks)
  }

  @Test func everyGoldenFileIsUsed() throws {
    let files = try FileManager.default.contentsOfDirectory(atPath: Fixtures.url("reports").path())
    #expect(files.filter { !$0.hasPrefix(".") }.sorted() == (Self.reports.flatMap(\.files) + Self.twoWeeks).sorted())
  }
}
