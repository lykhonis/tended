import Foundation

func withTemporaryFolder(
  isolation: isolated (any Actor)? = #isolation, _ work: (String) async throws -> Void
) async throws {
  let folder = FileManager.default.temporaryDirectory.appending(path: "tracker-app-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  try await work(folder.path(percentEncoded: false))
}
