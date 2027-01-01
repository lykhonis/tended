import TrackerCore

enum InFront {
  case page(ProofPage)
  case source, accessibilityModes, withheld

  func isShown(by sight: Sight) -> Bool {
    switch self {
    case .page(let page): sight.window.map(page.isShown) ?? false
    case .source: sight.window?.address?.scheme == "view-source"
    case .accessibilityModes: sight.reading.showsAccessibilityModes
    case .withheld: sight.isWithheld
    }
  }

  func isRead(by sight: Sight, with route: TabRoute) -> Bool {
    guard isShown(by: sight) else { return false }
    guard route.givesTitles else { return true }
    switch self {
    case .page(let page) where !page.titles.isEmpty: return page.titles.contains { $0 == sight.window?.title }
    case .page, .source: return sight.titleThatChromeGave != nil
    case .accessibilityModes, .withheld: return true
    }
  }
}

extension ProofPage {
  func isShown(by window: ShownWindow) -> Bool {
    window.address != nil && window.address == WebAddress.stored(from: address)
  }
}

extension Sight {
  var isWithheld: Bool { front == .withheld }

  var titleThatChromeGave: String? {
    if case .tab(_, let title) = reading.tab { title } else { nil }
  }

  func shows(otherThan expected: [InFront]) -> Bool {
    let showsAny = window?.address != nil || isWithheld || reading.showsAccessibilityModes
    return showsAny && !expected.contains { $0.isShown(by: self) }
  }
}

extension ShownWindow {
  var leak: String? {
    let text = "\(self)"
    let forbidden = [ProofPages.forbiddenWord, ProofPages.excludedHost, ProofPages.privateHost]
    if forbidden.contains(where: text.contains) { return "A row held a private or an excluded page" }
    if text.contains(ProofPages.queryMark) { return "A row held the query of an address" }
    if let address, address.host == nil, title != nil {
      return "A row held a title beside an address without a host"
    }
    return nil
  }
}
