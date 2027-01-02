import Foundation
import Security

enum CodeSignature: Equatable {
  case hardened
  case notHardened
  case unreadable(OSStatus)

  // `kSecCodeSignatureRuntime` of Security/CSCommon.h, which Swift does not import.
  private static let runtimeFlag: UInt32 = 0x10000

  var isHardened: Bool { self == .hardened }

  static func ofRunningCode() -> CodeSignature {
    var code: SecCode?
    let found = SecCodeCopySelf([], &code)
    guard found == errSecSuccess, let code else { return .unreadable(found) }
    var file: SecStaticCode?
    let located = SecCodeCopyStaticCode(code, [], &file)
    guard located == errSecSuccess, let file else { return .unreadable(located) }
    var information: CFDictionary?
    let read = SecCodeCopySigningInformation(file, [], &information)
    guard read == errSecSuccess else { return .unreadable(read) }
    let values = information as? [String: Any]
    guard let flags = values?[kSecCodeInfoFlags as String] as? UInt32 else { return .notHardened }
    return flags & runtimeFlag == 0 ? .notHardened : .hardened
  }
}
