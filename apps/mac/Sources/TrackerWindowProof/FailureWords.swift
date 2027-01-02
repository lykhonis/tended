import TrackerCollect
import TrackerCore

extension TabFailure {
  var words: String {
    switch self {
    case .noPermission: "was not allowed by macOS"
    case .noWindow: "found no window"
    case .changed: "met a page that changed"
    case .failed: "got no usable answer"
    }
  }
}

extension WindowReadFailure {
  var words: String {
    switch self {
    case .noPermission: "was not allowed by macOS"
    case .noAnswer: "got no answer from the app"
    }
  }
}

extension AppleEventFailure {
  var words: String {
    switch self {
    case .notPermitted: "macOS did not allow it"
    case .noObject: "the window or the tab was gone"
    case .notAllowed: "it was not the proof's or had ended"
    case .late: "it did not answer in time"
    case .notMade: "the request could not be made"
    case .reported(let code): "it reported the error \(code)"
    }
  }
}
