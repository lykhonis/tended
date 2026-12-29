import Foundation

extension Config {
  /// The document as JSON, with every key written: a default as its value, so that a later default does not change what
  /// was stored, and a missing value as null. The same document gives the same bytes. A document that could not be read
  /// again stops the app.
  public static func encode(_ document: ConfigDocument) -> Data {
    // JSONEncoder does not refuse a decimal that is no number: it writes a bare NaN, which is no JSON.
    let rates = document.clients.flatMap { [$0.terms.rate, $0.terms.agentRate] }
    precondition(!rates.contains { $0?.perHour.isNaN == true }, "A rate that is no number cannot be stored")
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    do {
      return try encoder.encode(document)
    } catch {
      preconditionFailure("A configuration document could not be encoded: \(error)")
    }
  }

  /// Fails when a key is missing, also that of a value that may be null.
  public static func decode(_ data: Data) throws -> ConfigDocument {
    try JSONDecoder().decode(ConfigDocument.self, from: data)
  }
}
