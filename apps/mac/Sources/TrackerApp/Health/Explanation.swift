import Foundation
import System
import TrackerCore
import TrackerSetup

/// Something the owner should know, in plain words.
struct Explanation: Hashable, Sendable {
  let text: String
  /// What the system or opencode said, for a closer look.
  var technical: String?
  /// The folder the owner has to go to.
  var folder: String?

  static let placeInUse = "Another folder is in its place. Move it."

  /// `otherwise` is the text for an error the app has no words of its own for.
  static func of(_ error: any Error, otherwise: String = "Something went wrong.") -> Explanation {
    switch error {
    case let error as InstallError: of(error)
    case let error as OpencodeError: of(error)
    case let error as Errno: Explanation(text: otherwise, technical: error.description)
    default: Explanation(text: otherwise, technical: error.localizedDescription)
    }
  }

  private static func of(_ error: InstallError) -> Explanation {
    switch error {
    case .foreignFolder:
      Explanation(text: "Another folder is in the place of the plugin or the skill. Move it.")
    case .foreignFolderKept(let path):
      Explanation(text: "Another folder was in the place of the plugin or the skill. It was kept.", folder: path)
    case .busy: Explanation(text: "Another copy of the app is changing the plugin. Try again.")
    case .otherVolume:
      Explanation(text: "opencode’s configuration is on another volume than the app’s data. This is not supported.")
    case .outsideSandbox: Explanation(text: "A debug build changes only the separate opencode.")
    case .planChanged:
      Explanation(text: "The list of new files changed after it was shown. Nothing was installed. Try again.")
    case .unsupportedEntry(let path): Explanation(text: "The app is damaged. Install it again.", technical: path)
    }
  }

  private static func technical(_ fault: RegistrationFault) -> String {
    switch fault {
    case .mayNotBeRead: "service.json may not be read."
    case .notInKnownForm: "service.json is not in the known form."
    }
  }

  private static func of(_ error: OpencodeError) -> Explanation {
    switch error {
    case .notFound: Explanation(text: "opencode was not found. Install it, then open the app again.")
    case .notRunning: Explanation(text: "opencode is not running. Start it, then try again.")
    case .unreadableRegistration(let fault):
      Explanation(text: "The app could not find out whether opencode is running.", technical: technical(fault))
    case .timedOut: Explanation(text: "opencode did not answer in time.")
    case .unexpectedOutput: Explanation(text: "opencode gave an answer the app does not understand.")
    case .commandFailed(let exitCode, let stderr):
      Explanation(
        text: "opencode reported a failure.",
        technical: "Exit code \(exitCode). \(stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
    }
  }
}
