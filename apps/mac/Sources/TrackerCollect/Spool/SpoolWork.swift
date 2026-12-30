/// What the reader does with the spool and the store. Each can fail while the others work. The texts are names of files.
public enum SpoolWork: Hashable, Sendable {
  /// Listing the folder.
  case listing
  /// Listing the files that were put aside.
  case listingAside
  /// Reading which files the store holds a position for.
  case positions
  /// Storing all that is new in a file.
  case reading(String)
  /// Deleting a file that is finished, and forgetting its position.
  case cleaning(String)
  /// Finding out for the owner what state the spool is in.
  case status

  /// The file the work is about.
  public var file: String? {
    switch self {
    case .reading(let file), .cleaning(let file): file
    case .listing, .listingAside, .positions, .status: nil
    }
  }
}
