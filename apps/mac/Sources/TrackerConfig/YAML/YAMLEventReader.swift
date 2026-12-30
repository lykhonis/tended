import CYaml
import TrackerCore

/// Reads a text with libyaml, event by event, so that whoever takes the events can stop before anything grows.
final class YAMLEventReader {
  private let text: SourceText
  /// libyaml keeps pointers to its parser and to its input, so both stay in one place until the end.
  private let parser: UnsafeMutablePointer<yaml_parser_t>
  private let input: UnsafeMutableBufferPointer<UInt8>

  init(_ text: SourceText) {
    self.text = text
    parser = .allocate(capacity: 1)
    input = .allocate(capacity: text.bytes.count)
    _ = input.initialize(from: text.bytes)
    precondition(yaml_parser_initialize(parser) == 1, "No memory is left for the YAML parser.")
    yaml_parser_set_encoding(parser, YAML_UTF8_ENCODING)
    yaml_parser_set_input_string(parser, input.baseAddress, input.count)
  }

  deinit {
    yaml_parser_delete(parser)
    parser.deallocate()
    input.deallocate()
  }

  /// Not to be called again after an error or the end of the stream.
  func next() -> Result<YAMLEvent, Refusal> {
    while true {
      var event = yaml_event_t()
      guard yaml_parser_parse(parser, &event) == 1 else { return .failure(problem) }
      defer { yaml_event_delete(&event) }
      if let event = plain(event) { return .success(event) }
    }
  }

  /// nil for an event that says nothing about the file.
  private func plain(_ event: yaml_event_t) -> YAMLEvent? {
    switch event.type {
    case YAML_DOCUMENT_START_EVENT:
      let names = event.data.document_start.tag_directives
      return plain(event, .documentStart(namesTags: names.start != names.end))
    case YAML_SCALAR_EVENT:
      let scalar = event.data.scalar
      let characters = String(decoding: UnsafeBufferPointer(start: scalar.value, count: scalar.length), as: UTF8.self)
      return plain(
        event, .scalar(characters, quoted: scalar.style != YAML_PLAIN_SCALAR_STYLE), anchor: scalar.anchor,
        hasTag: scalar.tag != nil)
    case YAML_ALIAS_EVENT:
      return plain(event, .alias(String(cString: event.data.alias.anchor)))
    case YAML_SEQUENCE_START_EVENT:
      let list = event.data.sequence_start
      return plain(event, .listStart, anchor: list.anchor, hasTag: list.tag != nil)
    case YAML_MAPPING_START_EVENT:
      let map = event.data.mapping_start
      return plain(event, .mapStart, anchor: map.anchor, hasTag: map.tag != nil)
    case YAML_SEQUENCE_END_EVENT, YAML_MAPPING_END_EVENT:
      return plain(event, .collectionEnd)
    case YAML_STREAM_END_EVENT:
      return plain(event, .streamEnd)
    default:
      return nil
    }
  }

  private func plain(
    _ event: yaml_event_t, _ content: YAMLEvent.Content, anchor: UnsafeMutablePointer<yaml_char_t>? = nil,
    hasTag: Bool = false
  ) -> YAMLEvent {
    YAMLEvent(content: content, mark: SourceMark(event.start_mark), hasAnchor: anchor != nil, hasTag: hasTag)
  }

  /// The words of libyaml hold nothing of the file.
  private var problem: Refusal {
    let parser = parser.pointee
    guard let problem = parser.problem.map({ String(cString: $0) }) else {
      return Refusal(.syntax, SourceMark(line: 1, column: 1), "The YAML of the file cannot be read.")
    }
    if parser.error == YAML_READER_ERROR {
      // It has no line. libyaml stops at the first such character, so the character tells the place.
      let before = text.scalars.prefix { Int32(bitPattern: $0.value) != parser.problem_value }
      return Refusal(.syntax, SourceText.mark(after: before), "This is not valid YAML: \(problem).")
    }
    let context = parser.context.map { "\(String(cString: $0)) in line \(parser.context_mark.line + 1), " } ?? ""
    return Refusal(.syntax, SourceMark(parser.problem_mark), "This is not valid YAML: \(context)\(problem).")
  }
}

extension SourceMark {
  /// libyaml begins at 0.
  fileprivate init(_ mark: yaml_mark_t) {
    self.init(line: mark.line + 1, column: mark.column + 1)
  }
}
