import TrackerCollect

enum ImportRetry: Equatable {
  case started
  case refused
  case outdated(ImportProgress?)
}

extension HistoryImporting {
  func retry(_ failed: ImportProgress) async -> ImportRetry {
    let present = await progress
    guard present == failed, case .failed = failed.phase else { return .outdated(present) }
    return await start(range: failed.range) ? .started : .refused
  }
}
