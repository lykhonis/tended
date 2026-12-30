import TrackerCore

/// One step through a YAML text, as plain values.
struct YAMLEvent {
  enum Content {
    /// `namesTags`: a `%TAG` line stands before it.
    case documentStart(namesTags: Bool)
    case scalar(String, quoted: Bool)
    case alias(String)
    case listStart
    case mapStart
    case collectionEnd
    case streamEnd
  }

  let content: Content
  let mark: SourceMark
  let hasAnchor: Bool
  let hasTag: Bool
}
