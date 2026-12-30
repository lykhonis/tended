import Foundation

public enum ReportFormat: Sendable, Equatable {
  /// For a reader, with figures and days in the form of the locale.
  case markdown(Locale)
  /// For a spreadsheet, the same in every locale.
  case csv
}

/// Shows a report as text in UTF-8. It formats what it is given and calculates nothing.
public enum ReportRenderer {
  public static func render(_ report: ReportInput, format: ReportFormat) -> Data {
    switch format {
    case .markdown(let locale): Data(MarkdownReport(report, locale: locale).text.utf8)
    case .csv: Data(CSVReport(report).text.utf8)
    }
  }
}
