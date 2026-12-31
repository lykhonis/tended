import Foundation
import Testing
import TrackerCore

@testable import TrackerConfig

/// The service with real files and the real events of the system. The waits are shorter than those of the app.
@Suite(.serialized) struct RealFolderTests {
  private let root: TemporaryFolder
  private let files: SystemConfigFiles
  private let store = MemoryStore()
  private let power = Power()
  private let service: ConfigService

  init() throws {
    root = try TemporaryFolder()
    files = SystemConfigFiles(folder: "\(root.path)/example", applicationSupport: "\(root.path)/support")
    service = ConfigService(
      store: store.connection(power), files: files, productName: "Example", now: { 0 }, timeZone: { .gmt },
      wait: { [power] duration in
        try await Task.sleep(for: duration / 4)
        guard power.isOn else { throw Stopped() }
      }, onFailure: { _ in })
  }

  private func expect(_ isDone: () async throws -> Bool) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(60)
    while try await !isDone(), clock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    #expect(try await isDone())
  }

  private var file: String? { try? root.text("example/config.yaml") }

  @Test func editsDeletionsAndChangesOfTheAppMeetInTheFolder() async throws {
    try await service.start()
    #expect(file == emptyText)
    #expect(try root.entries("example") == Set(ConfigFile.allCases.map(\.rawValue)))

    let edit = handText(rate: "120")
    try root.write(edit, to: "example/config.yaml~")
    rename("\(root.path)/example/config.yaml~", files.paths.config)
    try await expect { store.versions.last?.source == edit }
    try await expect { try root.text("example/status.yaml").contains(sha(edit)) }

    #expect(try await service.submit(sample(rate: 130), appliesFrom: nil, versionInForce: 2) == .accepted(version: 3))
    #expect(file == appText(sample(rate: 130)))
    #expect(try await service.undo(version: 3, versionInForce: 3) == .undone(.holds(.version)))
    #expect(file == edit)

    unlink(files.paths.config)
    try await expect { file == edit }

    try root.write(brokenText, to: "example/config.yaml")
    try await expect { await service.overview.state == .invalid }
    #expect(file == brokenText)
    #expect(try await service.restoreShownFile() == .restored(.version))
    #expect(file == edit)
    #expect(store.versions.count == 3)

    try FileManager.default.removeItem(atPath: "\(root.path)/example")
    try await expect { file == edit }
    #expect(try root.mode("example") == S_IFDIR | 0o700)
    power.cut()
  }

  /// An agent that writes the file piece by piece, each piece a valid file.
  @Test func aFileThatIsWrittenSlowlyIsAcceptedWhole() async throws {
    try await service.start()
    let whole = "version: 1\nclients:\n- {id: client-a, name: Client A, currency: EUR, rate: 5}\nsettings:\n"
    let pieces = [whole, "  idleAfterSeconds: 200", "0\n", "  readingLimitSeconds: 30", "00\n"]
    FileManager.default.createFile(atPath: files.paths.config, contents: Data())
    let handle = try FileHandle(forWritingTo: URL(filePath: files.paths.config))
    for piece in pieces {
      try handle.write(contentsOf: Data(piece.utf8))
      try await Task.sleep(for: .milliseconds(30))
    }
    try handle.close()
    try await expect { store.versions.last?.source == pieces.joined() }
    power.cut()
  }
}
