import Foundation
import Testing
import TrackerCore
import TrackerTestSupport

@testable import TrackerApp

@Suite struct DayWordsTests {
  @Test(arguments: ["Day", "Window"]) func noTextOfTheWindowSaysUnassigned(folder: String) throws {
    let sources = Repository.macApp.appending(path: "Sources/TrackerApp/\(folder)")
    let files = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)
    #expect(!files.isEmpty)
    for file in files {
      let source = try String(contentsOf: file, encoding: .utf8)
      #expect(!source.contains(#/"[^"\n]*(?i:unassigned)[^"\n]*"/#), "\(file.lastPathComponent)")
    }
  }

  @Test func anUndoSaysWhatItTakesBack() {
    let range = { (kind: CorrectionKind) in
      DayUndo.range(
        Correction(
          id: "cor-1", kind: kind, sessionID: nil, startAt: InventedDay.wholeMorning.start,
          endAt: InventedDay.wholeMorning.end, clientID: nil, projectID: nil, createdAt: 1, revertedAt: nil))
    }
    let time = LocalTime(locale: Locale(identifier: "en_GB"), timeZone: .gmt)
    #expect(range(.exclude).title(time) == "Undo exclusion 09:00 – 10:00")
    #expect(range(.assign).title(time) == "Undo assignment 09:00 – 10:00")
    #expect(DayUndo.session(EffectSample.asked).title(time) == "Undo assignment of Tidy up the tools")
  }
}
