import TrackerCore

struct InventedWindows {
  enum TitleForm {
    case oneName
    case namesJoined(by: String)
  }

  enum Verdict {
    case own, nothing, other
  }

  let folder: String
  let names: Set<String>
  let form: TitleForm

  func judge(_ reading: WindowReading) -> Verdict {
    guard reading.tab == nil else { return .other }
    let title = reading.title.flatMap { $0.isEmpty ? nil : $0 }
    if let document = reading.document {
      return RealPath.isBelow(document, folder) && title.map(isInvented) ?? true ? .own : .other
    }
    guard let title else { return .nothing }
    return isInvented(title) ? .own : .other
  }

  private func isInvented(_ title: String) -> Bool {
    switch form {
    case .oneName: names.contains(title)
    case .namesJoined(let separator):
      title.split(separator: separator, omittingEmptySubsequences: false)
        .allSatisfy { names.contains(String($0)) }
    }
  }
}
