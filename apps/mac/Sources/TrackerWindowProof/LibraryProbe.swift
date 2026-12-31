import Foundation
import MachO

enum ProbeAnswer: Equatable {
  case loaded
  case notLoaded
  case unclear(String)
}

extension ProbeAnswer {
  init(printed: String) {
    switch printed.trimmingCharacters(in: .whitespacesAndNewlines) {
    case LibraryProbe.loadedWord: self = .loaded
    case LibraryProbe.notLoadedWord: self = .notLoaded
    case "": self = .unclear("It printed nothing")
    default: self = .unclear("It printed neither of the two words")
    }
  }
}

enum LibraryProbe {
  static let library = "/usr/lib/libpcap.A.dylib"
  static let loadedWord = "loaded"
  static let notLoadedWord = "not-loaded"

  private static let argument = "--probe"
  private static let variable = "DYLD_INSERT_LIBRARIES"

  static func isAsked(_ arguments: [String]) -> Bool { arguments == [argument] }

  static func word(forLibrary path: String) -> String {
    let isLoaded = (0..<_dyld_image_count()).contains { index in
      _dyld_get_image_name(index).map { String(cString: $0) == path } ?? false
    }
    return isLoaded ? loadedWord : notLoadedWord
  }

  static func environment(from given: [String: String], namesLibrary: Bool) -> [String: String] {
    var environment = given
    environment[variable] = namesLibrary ? library : nil
    return environment
  }

  static func ownStart(namesLibrary: Bool) -> ProbeAnswer {
    guard let executable = Bundle.main.executablePath else { return .unclear("The proof does not know its own file") }
    let environment = environment(from: ProcessInfo.processInfo.environment, namesLibrary: namesLibrary)
    switch Command.output(of: executable, [argument], environment: environment) {
    case .success(let printed): return ProbeAnswer(printed: printed)
    case .failure(let failure): return .unclear(failure.reason)
    }
  }
}
