/// One answer of opencode to a request for a list.
public struct HistoryPage<Item: Decodable>: Decodable {
  public let items: [Item]
  /// nil when the list ends here.
  public let nextCursor: String?

  private enum CodingKeys: CodingKey { case data, cursor }
  private enum CursorKeys: CodingKey { case next }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    items = try container.decode([Item].self, forKey: .data)
    nextCursor = try container.nestedContainer(keyedBy: CursorKeys.self, forKey: .cursor)
      .decodeIfPresent(String.self, forKey: .next)
  }
}
