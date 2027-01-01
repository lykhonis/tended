import CoreGraphics

enum NoticeLook {
  static let spacing: CGFloat = 6
  /// By which the button is higher than the headline, so that the headline stays when the button goes.
  static let buttonOverhang: CGFloat = 3
  static let wrappedPadding: CGFloat = 2
  static let listHeight: CGFloat = 98
  static let entriesThatFillTheList = 5

  enum Symbol {
    static let changed = "slider.horizontal.3"
    static let undone = "arrow.uturn.backward"
  }
}
