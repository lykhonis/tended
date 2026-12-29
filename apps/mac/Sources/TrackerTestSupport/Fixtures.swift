import Foundation

public enum Fixtures {
  public static func url(_ relativePath: String) -> URL {
    repositoryRoot.appending(path: "packages/fixtures").appending(path: relativePath)
  }

  private static let repositoryRoot = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in
    url.deletingLastPathComponent()
  }
}
