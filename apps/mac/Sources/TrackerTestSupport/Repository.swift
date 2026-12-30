import Foundation

public enum Repository {
  public static let root = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
  public static let macApp = root.appending(path: "apps/mac")
}
