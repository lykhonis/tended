import Foundation
import TrackerCore

/// The background service of opencode, as it registers itself in opencode's state folder. A client that names no server
/// starts the service when none runs, and replaces one of another version. One that names this server does neither.
struct OpencodeService: Decodable {
  private struct Info: Decodable { let pid: Int32 }

  private static let registration = "service.json"
  /// The commands that need no server.
  private static let commandsWithoutService = [["--version"], ["debug", "paths"]]

  private let url: String
  let pid: Int32
  private let password: String?

  static func isNeeded(for arguments: [String]) -> Bool { !commandsWithoutService.contains(arguments) }

  /// `nil` when none is registered. The registration of one that has died can still be there.
  static func registered(in stateFolder: String) throws(OpencodeError) -> OpencodeService? {
    let content: Data
    do {
      content = try Data(contentsOf: URL(filePath: "\(stateFolder)/\(registration)"))
    } catch CocoaError.fileReadNoSuchFile {
      return nil
    } catch {
      throw .unreadableRegistration(.mayNotBeRead)
    }
    guard let service = try? JSONDecoder().decode(Self.self, from: content), service.hasWebAddress else {
      throw .unreadableRegistration(.notInKnownForm)
    }
    return service
  }

  /// Whether the address is one of a web server, on whatever host.
  private var hasWebAddress: Bool {
    guard let address = URL(string: url, encodingInvalidCharacters: false), let scheme = address.scheme?.lowercased(),
      let host = address.host()
    else { return false }
    return ["http", "https"].contains(scheme) && !host.isEmpty
  }

  /// The arguments that make opencode ask this service and no other.
  func naming(_ arguments: [String]) -> [String] { arguments + ["--server", url] }

  var infoArguments: [String] { naming(["api", "get", "/api/info"]) }

  /// The password stays out of the arguments, which every process of the Mac can read.
  var environment: [String: String] { password.map { ["OPENCODE_PASSWORD": $0] } ?? [:] }

  /// Whether this is the answer of the registered process to `infoArguments`.
  func isAnswer(_ output: CommandOutput) -> Bool {
    output.exitCode == 0 && (try? JSONDecoder().decode(Info.self, from: output.stdout))?.pid == pid
  }
}
