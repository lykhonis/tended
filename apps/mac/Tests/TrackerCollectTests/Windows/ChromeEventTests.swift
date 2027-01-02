import Foundation
import Testing

@testable import TrackerCollect

@Suite struct ChromeEventTests {
  private func text(_ code: UInt32) -> String {
    String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self)
  }

  private func code(_ text: String) -> UInt32 { text.utf8.reduce(0) { $0 << 8 | UInt32($1) } }

  private func described(_ value: NSAppleEventDescriptor?) -> String {
    guard let value else { return "none" }
    func field(_ keyword: String) -> String { described(value.forKeyword(code(keyword))) }
    switch text(value.descriptorType) {
    case "obj ": return "\(field("want"))[\(field("form")) \(field("seld"))] of \(field("from"))"
    case "insl": return "\(field("kpos")) of \(field("kobj"))"
    case "null": return "app"
    case "type": return text(value.typeCodeValue)
    case "enum": return text(value.enumCodeValue)
    case "abso": return String(decoding: value.data.reversed(), as: UTF8.self)
    case "reco":
      let items = (1...value.numberOfItems).map { index in
        text(value.keywordForDescriptor(at: index)) + ": " + described(value.atIndex(index))
      }
      return items.joined(separator: ", ")
    default: return value.stringValue ?? "none"
    }
  }

  struct Expected: Sendable {
    let event: ChromeEvent
    let name: String
    let parameters: [String: String]
  }

  private static let window = "cwin[ID   7] of app"
  private static let tab = "CrTb[ID   70] of \(window)"
  private static let page = "http://one.example/"

  private static let events: [Expected] = [
    Expected(
      event: .get(.id, of: .frontWindow), name: "coregetd",
      parameters: ["----": "prop[prop ID  ] of cwin[indx 1] of app"]),
    Expected(
      event: .get(.mode, of: .window(id: "7")), name: "coregetd", parameters: ["----": "prop[prop mode] of \(window)"]),
    Expected(
      event: .get(.id, of: .activeTab(window: "7")), name: "coregetd",
      parameters: ["----": "prop[prop ID  ] of prop[prop acTa] of \(window)"]),
    Expected(
      event: .get(.address, of: .tab(id: "70", window: "7")), name: "coregetd",
      parameters: ["----": "prop[prop URL ] of \(tab)"]),
    Expected(
      event: .set(.address, of: .tab(id: "70", window: "7"), to: .text(page)), name: "coresetd",
      parameters: ["----": "prop[prop URL ] of \(tab)", "data": page]),
    Expected(
      event: .set(.activeTab, of: .window(id: "7"), to: .object(.tab(id: "70", window: "7"))), name: "coresetd",
      parameters: ["----": "prop[prop acTa] of \(window)", "data": tab]),
    Expected(
      event: .makeWindow(mode: "incognito"), name: "corecrel", parameters: ["kocl": "cwin", "prdt": "mode: incognito"]),
    Expected(
      event: .makeTab(window: "7", address: page), name: "corecrel",
      parameters: ["kocl": "CrTb", "insh": "end  of CrTb[indx all ] of \(window)", "prdt": "URL : \(page)"]),
    Expected(event: .close(.window(id: "7")), name: "coreclos", parameters: ["----": window]),
  ]

  @Test(arguments: events)
  func anEventNamesTheProcessAndWhatItAsks(expected: Expected) throws {
    let made = try #require(expected.event.descriptor(to: 41))
    #expect(text(made.eventClass) + text(made.eventID) == expected.name)
    let target = try #require(made.attributeDescriptor(forKeyword: code("addr")))
    #expect(text(target.descriptorType) == "kpid")
    #expect(target.data.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) } == 41)
    #expect(made.numberOfItems == expected.parameters.count)
    for (keyword, value) in expected.parameters {
      #expect(described(made.paramDescriptor(forKeyword: code(keyword))) == value)
    }
  }

  @Test func noEventRunsAScriptOrQuits() {
    #expect(ChromeEvent.Name.allCases.map(\.rawValue) == ["getd", "setd", "crel", "clos"])
  }

  private func reply(_ keyword: String, _ value: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
    let reply = NSAppleEventDescriptor(
      eventClass: code("aevt"), eventID: code("ansr"), targetDescriptor: nil, returnID: 0, transactionID: 0)
    reply.setParam(value, forKeyword: code(keyword))
    return reply
  }

  @Test func aReplyIsReadByItsKind() throws {
    #expect(AppleEventAnswer.read(reply("----", .init(string: "sample"))) == .success(.text("sample")))
    #expect(AppleEventAnswer.read(reply("----", .init(boolean: true))) == .success(.flag(true)))
    #expect(AppleEventAnswer.read(reply("----", .init(boolean: false))) == .success(.flag(false)))
    #expect(AppleEventAnswer.read(reply("----", .init(typeCode: code("msng")))) == .success(.nothing))
    #expect(AppleEventAnswer.read(reply("xxxx", .init(string: "sample"))) == .success(.nothing))
    let window = try #require(ChromeObject.window(id: "7").specifier)
    #expect(AppleEventAnswer.read(reply("----", window)) == .success(.object(id: "7")))
  }

  @Test(
    arguments: [
      (-1743, .notPermitted), (-1744, .notPermitted), (-1728, .noObject), (-1719, .noObject), (-1712, .late),
      (-600, .reported(-600)),
    ] as [(Int32, AppleEventFailure)])
  func anErrorIsNamedByItsCode(number: Int32, failure: AppleEventFailure) {
    #expect(AppleEventAnswer.read(reply("errn", .init(int32: number))) == .failure(failure))
    #expect(AppleEventFailure(code: Int(number)) == failure)
  }
}
