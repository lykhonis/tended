/// The answer of opencode's `plugin.list`, as far as the check reads it.
struct PluginList: Decodable {
  struct Entry: Decodable {
    let source: Source
    let state: State
  }

  struct Source: Decodable {
    let type: String
    /// The plugin's folder, for the type `local`.
    let path: String?
  }

  enum State: Decodable {
    case active
    case failed(error: String)

    private enum Status: String, Decodable { case active, failed }
    private enum CodingKeys: CodingKey { case status, error }

    init(from decoder: any Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      self =
        switch try values.decode(Status.self, forKey: .status) {
        case .active: .active
        case .failed: .failed(error: try values.decode(String.self, forKey: .error))
        }
    }
  }

  let data: [Entry]
}
