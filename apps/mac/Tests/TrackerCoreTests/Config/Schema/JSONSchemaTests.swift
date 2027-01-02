import Foundation
import Testing
import TrackerCore

private indirect enum JSON: Decodable, Equatable {
  case object([String: JSON])
  case list([JSON])
  case integer(Int)
  case boolean(Bool)
  case text(String)

  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if let value = try? container.decode(Bool.self) {
      self = .boolean(value)
    } else if let value = try? container.decode(Int.self) {
      self = .integer(value)
    } else if let value = try? container.decode(String.self) {
      self = .text(value)
    } else if let value = try? container.decode([JSON].self) {
      self = .list(value)
    } else {
      self = .object(try container.decode([String: JSON].self))
    }
  }

  subscript(_ key: String) -> JSON? {
    guard case .object(let values) = self else { return nil }
    return values[key]
  }

  var properties: [String: JSON] {
    guard case .object(let values)? = self["properties"] else { return [:] }
    return values
  }

  var integer: Int? {
    guard case .integer(let value) = self else { return nil }
    return value
  }
}

@Suite struct JSONSchemaTests {
  private let schema: JSON
  private let settings: JSON
  private let client: JSON
  private let project: JSON
  private let folder: JSON
  private let sharedFolder: JSON
  private let site: JSON
  private let app: JSON
  private let ignoredSite: JSON
  private let capture: JSON

  init() throws {
    schema = try JSONDecoder().decode(JSON.self, from: Config.jsonSchema())
    settings = try #require(schema.properties["settings"])
    client = try #require(schema.properties["clients"]?["items"])
    project = try #require(client.properties["projects"]?["items"])
    folder = try #require(client.properties["folders"]?["items"])
    sharedFolder = try #require(schema.properties["sharedFolders"]?["items"])
    site = try #require(client.properties["sites"]?["items"])
    app = try #require(client.properties["apps"]?["items"])
    ignoredSite = try #require(schema.properties["ignoredSites"]?["items"])
    capture = try #require(schema.properties["capture"])
  }

  private static let settingKeys: Set = [
    "idleAfterSeconds", "attendedWaitLimitSeconds", "readingSecondsPer1000Tokens", "readingLimitSeconds",
    "agentRunLimitSeconds", "roundingStepMinutes", "roundingMode",
  ]
  private static let clientKeys: Set = [
    "id", "name", "archived", "rate", "currency", "agentBilled", "agentRate", "agentGrouping", "attendedWaitBilled",
    "attendedWaitLimitSeconds", "roundingStepMinutes", "roundingMode", "projects", "folders", "sites", "apps",
  ]

  private let refused =
    #"\u0000-\u001F\u007F-\u009F\u00AD-\u00AD\u061C-\u061C\u200B-\u200B\u200E-\u200F\u2028-\u202E\u2066-\u2069\uFEFF-\uFEFF"#

  @Test func itNamesTheKeysOfTheFile() {
    #expect(
      Set(schema.properties.keys) == [
        "version", "settings", "clients", "ignoredFolders", "sharedFolders", "ignoredSites", "ignoredApps", "capture",
      ])
    #expect(Set(settings.properties.keys) == Self.settingKeys)
    #expect(Set(client.properties.keys) == Self.clientKeys)
    #expect(Set(project.properties.keys) == ["id", "name", "archived"])
    #expect(Set(folder.properties.keys) == ["path", "project"])
    #expect(Set(sharedFolder.properties.keys) == ["path"])
    #expect(Set(site.properties.keys) == ["host", "port", "path", "project"])
    #expect(Set(app.properties.keys) == ["bundle", "project"])
    #expect(Set(ignoredSite.properties.keys) == ["host", "port", "path"])
    #expect(Set(capture.properties.keys) == ["windows", "chromeTabs", "excludedApps", "excludedSites"])
  }

  private var maps: [JSON] {
    [schema, settings, client, project, folder, sharedFolder, site, app, ignoredSite, capture]
  }

  @Test func noMapTakesAnotherKey() {
    for map in maps {
      #expect(map["type"] == .text("object"))
      #expect(map["additionalProperties"] == .boolean(false))
    }
  }

  @Test func itNamesTheRequiredKeys() {
    #expect(schema["required"] == .list([.text("version")]))
    #expect(settings["required"] == nil)
    #expect(client["required"] == .list([.text("id"), .text("name")]))
    #expect(project["required"] == .list([.text("id"), .text("name")]))
    #expect(folder["required"] == .list([.text("path")]))
    #expect(sharedFolder["required"] == .list([.text("path")]))
    #expect(site["required"] == .list([.text("host")]))
    #expect(app["required"] == .list([.text("bundle")]))
    #expect(ignoredSite["required"] == .list([.text("host")]))
    #expect(capture["required"] == nil)
  }

  /// Each map is read with every key that any map has, so a key only one of the two knows is found.
  @Test func theReaderTakesExactlyTheKeysOfEachMap() {
    let everyKey = maps.reduce(into: Set(["other"])) {
      $0.formUnion($1.properties.keys)
    }
    let places: [(JSON, (ConfigTreeEntry) -> ConfigTree)] = [
      (schema, { .map([$0], nil) }),
      (settings, { map("settings", .map([$0], nil)) }),
      (client, { map("clients", .list([.map([$0], nil)], nil)) }),
      (project, { map("clients", .list([map("projects", .list([.map([$0], nil)], nil))], nil)) }),
      (folder, { map("clients", .list([map("folders", .list([.map([$0], nil)], nil))], nil)) }),
      (sharedFolder, { map("sharedFolders", .list([.map([$0], nil)], nil)) }),
      (site, { map("clients", .list([map("sites", .list([.map([$0], nil)], nil))], nil)) }),
      (app, { map("clients", .list([map("apps", .list([.map([$0], nil)], nil))], nil)) }),
      (ignoredSite, { map("ignoredSites", .list([.map([$0], nil)], nil)) }),
      (capture, { map("capture", .map([$0], nil)) }),
    ]
    #expect(places.count == maps.count)
    for (schema, tree) in places {
      let taken = everyKey.filter { key in
        let entry = ConfigTreeEntry(key: key, keyMark: nil, value: .scalar("", quoted: false, nil))
        return !readIssues(tree(entry)).contains { $0.code == .unknownKey }
      }
      #expect(taken == Set(schema.properties.keys))
    }
  }

  @Test func theReaderHasTheSameRanges() throws {
    let names = Self.settingKeys.subtracting(["roundingMode"])
    for (key, node) in settings.properties where names.contains(key) {
      try expectSameRange(node) { readIssues(map("settings", map(key, $0))) }
    }
    for key in ["attendedWaitLimitSeconds", "roundingStepMinutes"] {
      try expectSameRange(try #require(client.properties[key])) {
        readIssues(map("clients", .list([map(key, $0)], nil)))
      }
    }
    try expectSameRange(try #require(ignoredSite.properties["port"])) {
      readIssues(map("ignoredSites", .list([map("port", $0)], nil)))
    }
    try expectSameRange(try #require(schema.properties["version"])) { readIssues(map("version", $0)) }
  }

  @Test func theDefaultsAreTheOnesOfTheConfiguration() {
    let defaults = GlobalSettings.defaults
    #expect(settings.properties["idleAfterSeconds"]?["default"] == .integer(defaults.idleAfterSeconds))
    #expect(settings.properties["attendedWaitLimitSeconds"]?["default"] == .integer(900))
    #expect(settings.properties["roundingMode"]?["default"] == .text(defaults.roundingMode.rawValue))
    #expect(client.properties["agentBilled"]?["default"] == .boolean(BillingTerms.defaults.agentBilled))
    #expect(client.properties["archived"]?["default"] == .boolean(false))
    #expect(client.properties["roundingMode"]?["default"] == nil)
    #expect(client.properties["rate"]?["default"] == nil)
    #expect(capture.properties["windows"]?["default"] == .boolean(false))
    #expect(capture.properties["chromeTabs"]?["default"] == .boolean(false))
  }

  @Test func eachTypeIsDescribed() {
    #expect(
      settings.properties["roundingMode"]?["enum"] == .list([.text("up"), .text("nearest"), .text("none")]))
    #expect(client.properties["agentBilled"]?["type"] == .text("boolean"))
    #expect(
      client.properties["id"]
        == .object([
          "type": .text("string"), "minLength": .integer(1), "maxLength": .integer(64),
          "pattern": .text("^[a-z0-9]+(-[a-z0-9]+)*$"),
        ]))
    #expect(
      client.properties["name"]
        == .object([
          "type": .text("string"), "minLength": .integer(1), "maxLength": .integer(100),
          "pattern": .text("^[^\(refused)]*$"),
        ]))
    #expect(folder.properties["path"]?["maxLength"] == .integer(1024))
    #expect(folder.properties["path"]?["pattern"] == .text("^(?:/(?!\\.\\.?(?![^/]))[^/\(refused)]+)+$"))
    #expect(
      client.properties["rate"]
        == .object([
          "type": .list([.text("string"), .text("number")]), "minimum": .integer(0),
          "pattern": .text("^[0-9]{1,34}(\\.[0-9]{1,4})?$"),
        ]))
    #expect(client.properties["currency"] == .object(["type": .text("string"), "pattern": .text("^[A-Z]{3}$")]))
    #expect(schema.properties["ignoredFolders"]?["type"] == .text("array"))
    #expect(schema.properties["ignoredFolders"]?["items"] == folder.properties["path"])
    #expect(schema.properties["sharedFolders"]?["type"] == .text("array"))
    #expect(sharedFolder.properties["path"] == folder.properties["path"])
    #expect(
      site.properties["host"]
        == .object([
          "type": .text("string"), "maxLength": .integer(253),
          "pattern": .text("^[a-z0-9-]+(\\.[a-z0-9-]+)*$"),
        ]))
    #expect(
      site.properties["path"]
        == .object([
          "type": .text("string"), "maxLength": .integer(1024),
          "pattern": .text("^/[^?#\(refused)]*[^/?#\(refused)]$"),
        ]))
    #expect(
      app.properties["bundle"]
        == .object([
          "type": .text("string"), "maxLength": .integer(255), "pattern": .text("^[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)*$"),
        ]))
    #expect(ignoredSite.properties["host"] == site.properties["host"])
    #expect(capture.properties["excludedSites"]?["items"] == site.properties["host"])
    #expect(capture.properties["excludedApps"]?["items"] == app.properties["bundle"])
    #expect(schema.properties["ignoredApps"]?["items"] == app.properties["bundle"])
  }

  @Test func itIsAlwaysTheSameBytes() {
    #expect(Config.jsonSchema() == Config.jsonSchema())
    #expect(schema["$schema"] == .text("http://json-schema.org/draft-07/schema#"))
  }

  private func map(_ key: String, _ value: ConfigTree) -> ConfigTree {
    .map([ConfigTreeEntry(key: key, keyMark: nil, value: value)], nil)
  }

  private func expectSameRange(_ node: JSON, read: (ConfigTree) -> [ConfigIssue]) throws {
    #expect(node["type"] == .text("integer"))
    let lowest = try #require(node["minimum"]?.integer)
    let highest = try #require(node["maximum"]?.integer)
    func isInRange(_ number: Int) -> Bool {
      !read(.scalar(String(number), quoted: false, nil)).contains {
        [.outOfRange, .wrongType, .unsupportedVersion].contains($0.code)
      }
    }
    #expect(isInRange(lowest) && isInRange(highest))
    #expect(!isInRange(lowest - 1) && !isInRange(highest + 1))
  }
}
