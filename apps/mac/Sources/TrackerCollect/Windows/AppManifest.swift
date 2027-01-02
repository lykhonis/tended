import Foundation

struct AppManifest: Sendable, Equatable {
  private static let webSchemes: Set<String> = ["http", "https"]
  static let unreadable = AppManifest(declaresWebAddresses: true, parent: nil, startAddress: nil)

  let declaresWebAddresses: Bool
  let parent: String?
  let startAddress: String?

  static func read(from bundle: URL) -> AppManifest {
    guard let data = try? Data(contentsOf: bundle.appending(path: "Contents/Info.plist")),
      let values = try? PropertyListDecoder().decode(Values.self, from: data)
    else { return unreadable }
    let schemes = (values.addressTypes ?? []).flatMap { $0.schemes ?? [] }
    return AppManifest(
      declaresWebAddresses: schemes.contains { webSchemes.contains($0.lowercased()) }, parent: values.parent,
      startAddress: values.startAddress)
  }

  private struct Values: Decodable {
    struct AddressType: Decodable {
      let schemes: [String]?

      enum CodingKeys: String, CodingKey { case schemes = "CFBundleURLSchemes" }
    }

    let addressTypes: [AddressType]?
    let parent: String?
    let startAddress: String?

    enum CodingKeys: String, CodingKey {
      case addressTypes = "CFBundleURLTypes"
      case parent = "CrBundleIdentifier"
      case startAddress = "CrAppModeShortcutURL"
    }
  }
}
