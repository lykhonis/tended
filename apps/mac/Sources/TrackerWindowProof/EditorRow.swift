import Foundation
import TrackerCore

struct EditorRow {
  let parts: RowParts

  private var files: ProofFiles { parts.stage.files }

  func run() async throws -> [PartResult] {
    let part = try await parts.part(.vsCode) {
      var seen: [String] = []
      for (name, opened, document) in cases {
        let finding = try await look(at: opened, for: document)
        guard finding.outcome == .passed else { return .failed("\(name): \(finding.seen)") }
        seen.append("\(name): \(finding.seen)")
        let left = try await parts.stage.quitAll()
        guard left.isEmpty else { return .failed("\(name): \(RowParts.leftOpen(left))") }
      }
      return .passed("\(seen.joined(separator: ". ")). The titles are in the recording")
    }
    return [part]
  }

  private var cases: [(name: String, opened: [String], document: ExpectedDocument?)] {
    [
      (
        "A file open", [files.project, files.projectFile], ExpectedDocument(path: files.projectFile)
      ),
      ("No file open", [files.project], nil),
      (
        "Two folders in one workspace", [files.workspace, files.secondProjectFile],
        ExpectedDocument(path: files.secondProjectFile)
      ),
    ]
  }

  private func look(at opened: [String], for document: ExpectedDocument?) async throws -> Finding {
    let folder = URL(filePath: files.project).lastPathComponent
    let isExpected: (ShownWindow) -> Bool = { window in
      document?.isNamed(by: window) ?? (window.title?.contains(folder) ?? false)
    }
    switch try await parts.stage.start(files.editor(opened), until: isExpected) {
    case .failure(let failure): return .failed(failure.words)
    case .success(let started):
      let window = started.seen.window
      if let document {
        if let problem = document.problem(in: window) { return .failed(problem) }
        return .passed("It names the file")
      }
      if case .missed = started.seen { return .failed("the title does not name the folder") }
      if window?.document != nil { return .failed("it reported a document") }
      return .passed("It names no document")
    }
  }
}
