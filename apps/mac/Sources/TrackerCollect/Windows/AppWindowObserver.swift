import ApplicationServices

final class AppWindowObserver: WindowObserving {
  private static let notifications = [kAXFocusedWindowChangedNotification, kAXTitleChangedNotification]

  // Set once, and used by no two threads at a time: after `init` only the main thread touches it.
  nonisolated(unsafe) private let observer: AXObserver
  private let onChange: @Sendable () -> Void

  init?(processID: Int32, onChange: @escaping @Sendable () -> Void) {
    var created: AXObserver?
    let tell: AXObserverCallback = { _, _, _, context in
      guard let context else { return }
      Unmanaged<AppWindowObserver>.fromOpaque(context).takeUnretainedValue().onChange()
    }
    guard AXObserverCreate(processID, tell, &created) == .success, let created else { return nil }
    observer = created
    self.onChange = onChange

    let app = AccessibilityElement.app(processID: processID)
    let context = Unmanaged.passUnretained(self).toOpaque()
    for name in Self.notifications {
      guard AXObserverAddNotification(created, app.element, name as CFString, context) == .success else { return nil }
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
  }

  func stop() {
    // On the main thread no callback runs meanwhile, and this block keeps the object alive until then.
    DispatchQueue.main.async {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(self.observer), .commonModes)
    }
  }
}
