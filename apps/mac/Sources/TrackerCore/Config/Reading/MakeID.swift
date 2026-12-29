import Foundation

extension Config {
  /// An identifier for a new client or project: its name in lower case and without accents, with one hyphen for each
  /// run of characters other than `a` to `z` and digits, and with a number at its end while it is taken.
  public static func makeID(name: String, taken: Set<String>) -> String {
    let name = String(name.unicodeScalars.prefix(ConfigFields.nameLength.upperBound))
    let latin = name.applyingTransform(StringTransform(rawValue: "Latin-ASCII"), reverse: false) ?? name
    let words = latin.lowercased().split { !$0.isASCII || !($0.isLetter || $0.isNumber) }
    let base = words.isEmpty ? "unnamed" : words.joined(separator: "-")
    var id = shortened(base, by: 0)
    var number = 2
    while taken.contains(id) {
      let ending = "-\(number)"
      id = shortened(base, by: ending.count) + ending
      number += 1
    }
    return id
  }

  /// Cut to the length of an identifier without `reserved` characters, and never after a hyphen.
  private static func shortened(_ base: String, by reserved: Int) -> String {
    let cut = base.prefix(ConfigFields.identifierLength.upperBound - reserved)
    return String(cut.hasSuffix("-") ? cut.dropLast() : cut)
  }
}
