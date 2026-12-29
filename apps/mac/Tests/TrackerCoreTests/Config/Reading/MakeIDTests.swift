import Testing
import TrackerCore
import TrackerTestSupport

@Suite struct MakeIDTests {
  @Test(arguments: [
    ("Client A", "client-a"), ("ACME", "acme"), ("  Blue & Sons, Ltd. ", "blue-sons-ltd"), ("a--b__c", "a-b-c"),
    ("1e3", "1e3"), ("Zürich", "zurich"), ("Zu\u{308}rich", "zurich"), ("Łódź", "lodz"), ("Straße", "strasse"),
    ("Ærø", "aero"), ("İstanbul", "istanbul"), ("Привет 2", "2"), ("Line\r\nbreak", "line-break"),
    (String(repeating: "a", count: 65), String(repeating: "a", count: 64)),
    (String(repeating: "a", count: 63) + " b", String(repeating: "a", count: 63)),
    ("", "unnamed"), ("日本", "unnamed"), ("---", "unnamed"),
  ])
  func aNameBecomesAnIdentifier(name: String, id: String) {
    #expect(Config.makeID(name: name, taken: []) == id)
  }

  @Test func aNumberIsAddedWhileItIsTaken() {
    #expect(Config.makeID(name: "Client A", taken: ["client-a"]) == "client-a-2")
    #expect(Config.makeID(name: "Client A", taken: ["client-a", "client-a-2", "client-a-3"]) == "client-a-4")
    #expect(Config.makeID(name: "Client A", taken: ["client-a-2"]) == "client-a")
    #expect(Config.makeID(name: "日本", taken: ["unnamed"]) == "unnamed-2")
    let long = String(repeating: "a", count: 64)
    #expect(Config.makeID(name: long, taken: [long]) == String(repeating: "a", count: 62) + "-2")
    let hyphen = String(repeating: "a", count: 61) + "-bc"
    #expect(Config.makeID(name: hyphen, taken: [hyphen]) == String(repeating: "a", count: 61) + "-2")
  }

  @Test(arguments: 0..<300 as Range<UInt64>)
  func theReaderAcceptsEveryIdentifier(seed: UInt64) throws {
    var generator = SeededGenerator(seed: seed)
    let characters = Array("abzAZ09 -_./éßŁ½日\u{301}\n👩‍💻İK")
    var clients: [ConfigClient] = []
    for number in 0..<12 {
      let length = Int.random(in: 0...80, using: &generator)
      let name = String((0..<length).compactMap { _ in characters.randomElement(using: &generator) })
      let id = Config.makeID(name: number % 3 == 0 ? "Same" : name, taken: Set(clients.map(\.id)))
      clients.append(client(id, name: "Name \(number)"))
    }
    #expect(Config.validate(document(clients), current: Config.empty) == [])
  }
}
