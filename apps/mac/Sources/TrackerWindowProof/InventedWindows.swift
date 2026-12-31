import TrackerCore

struct InventedWindows {
  enum TitleForm {
    case oneName
    case namesJoined(by: String)
  }

  enum Verdict {
    case own, nothing, accessibilityModes, mixed, other
  }

  let folder: String
  let names: Set<String>
  let form: TitleForm
  var pages: [ProofPage] = []

  func judge(_ reading: WindowReading) -> Verdict {
    if let tab = reading.tab {
      guard !pages.isEmpty, reading.title == nil, reading.document == nil else { return .other }
      return judge(tab)
    }
    let title = reading.title.flatMap { $0.isEmpty ? nil : $0 }
    if let document = reading.document {
      return RealPath.isBelow(document, folder) && title.map(isInvented) ?? true ? .own : .other
    }
    guard let title else { return .nothing }
    return isInvented(title) ? .own : .other
  }

  private func judge(_ tab: TabAnswer) -> Verdict {
    guard case .tab(let address, let title) = tab else { return .own }
    if address.hasSameBytes(as: ProofPages.accessibilityModes) { return .accessibilityModes }
    if ProofPages.empty.contains(where: address.hasSameBytes) { return .nothing }
    guard let page = pages.first(where: { [$0.address, $0.source].contains(where: address.hasSameBytes) }) else {
      return .other
    }
    guard let title, !title.isEmpty else { return .own }
    let isNamedByItsAddress = page.titles.isEmpty || address.hasSameBytes(as: page.source)
    let isOwn =
      isNamedByItsAddress
      ? Array(address.utf8).contains(Array(title.utf8)) : page.titles.contains(where: title.hasSameBytes)
    if isOwn { return .own }
    return pages.flatMap(\.titles).contains(where: title.hasSameBytes) ? .mixed : .other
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

extension String {
  // Texts of different bytes can be equal as strings.
  fileprivate func hasSameBytes(as other: String) -> Bool { utf8.elementsEqual(other.utf8) }
}
