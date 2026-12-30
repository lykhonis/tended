import Foundation

extension JSONEncoder {
  /// A new encoder for what is stored as JSON. The same value gives the same bytes.
  public static var stored: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return encoder
  }
}
