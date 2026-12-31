import Foundation
import TrackerCore

enum PlaceWords {
  static let you = "You"
  static let agents = "Agents"
  static let noClient = "No client"
  static let shared = "Shared"

  static func names(of places: [WorkPlace]) -> [WorkPlace: String] {
    let folders = FolderName.shortest(for: Set(places.compactMap(\.path)))
    return Dictionary(places.map { ($0, name($0, folders: folders)) }, uniquingKeysWith: { $1 })
  }

  static func isShared(_ place: WorkPlace) -> Bool {
    switch place {
    case .sharedFolder: true
    case .folder, .noFolder, .otherApps: false
    }
  }

  static func length(seconds: Int, locale: Locale = .autoupdatingCurrent) -> String {
    LocalTime(locale: locale).hoursAndMinutes(Int64(seconds) * 1000)
  }

  private static func name(_ place: WorkPlace, folders: [String: String]) -> String {
    switch place {
    case .folder(let path), .sharedFolder(let path): folders[path] ?? FolderName.last(of: path)
    case .noFolder: "No folder"
    case .otherApps: "Other apps"
    }
  }
}

extension WorkPlace {
  fileprivate var path: String? {
    switch self {
    case .folder(let path), .sharedFolder(let path): path
    case .noFolder, .otherApps: nil
    }
  }
}
