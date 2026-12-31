enum ClientWords {
  static func name(client: String, project: String?) -> String {
    [client, project].compactMap(\.self).joined(separator: ", ")
  }
}
