enum TabRoute: CaseIterable {
  case accessibility, appleEvents

  var ownRow: ProofRow {
    switch self {
    case .accessibility: .tabByAccessibility
    case .appleEvents: .tabByAppleEvents
    }
  }

  var reader: String {
    switch self {
    case .accessibility: "Accessibility reader"
    case .appleEvents: "Apple Events reader"
    }
  }

  var givesTitles: Bool { self == .appleEvents }

  var limits: String? {
    switch self {
    case .accessibility: "It reads no title, and it knows the mode only of an English Chrome with one profile"
    case .appleEvents: nil
    }
  }

  var recording: String {
    switch self {
    case .accessibility: "chrome-accessibility"
    case .appleEvents: "chrome-apple-events"
    }
  }
}
