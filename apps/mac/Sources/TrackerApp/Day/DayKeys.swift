import SwiftUI

extension View {
  func onDayKeys(_ model: DayModel) -> some View {
    onKeyPress(phases: [.down, .repeat]) { press in
      guard let key = DayKey(press.key, press.modifiers) else { return .ignored }
      if press.phase == .repeat, !key.repeatsWhileHeld { return .handled }
      return model.press(key) ? .handled : .ignored
    }
  }
}

extension KeyEquivalent {
  // The key above Return sends this character, and not the one of `delete`.
  fileprivate static let backspace = KeyEquivalent("\u{7F}")
}

extension DayKey {
  init?(_ key: KeyEquivalent, _ modifiers: EventModifiers) {
    let isExtending = modifiers.contains(.shift)
    guard modifiers.isDisjoint(with: [.command, .option, .control]) else { return nil }
    switch key {
    case .upArrow: self = .up
    case .downArrow: self = .down
    case .leftArrow: self = isExtending ? .extendLeft : .left
    case .rightArrow: self = isExtending ? .extendRight : .right
    case .return: self = .choose
    case .delete, .backspace, .deleteForward: self = .exclude
    case .escape: self = .escape
    default: return nil
    }
  }
}
