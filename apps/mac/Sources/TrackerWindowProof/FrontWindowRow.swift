import TrackerCore

struct FrontWindowRow {
  let parts: RowParts

  private var stage: Stage { parts.stage }
  private var files: ProofFiles { stage.files }

  func run() async throws -> [PartResult] {
    var results = [try await parts.part(.textEdit, followTexts)]
    results.append(
      try await parts.part(.vsCode) {
        try await follow(files.editor([files.project, files.projectFile]))
      })
    return results + TerminalRow.parts
  }

  private func followTexts() async throws -> Finding {
    let texts: Int32
    let first = document(files.firstText)
    let second = document(files.secondText)
    let isEither: (ShownWindow) -> Bool = { first.isNamed(by: $0) || second.isNamed(by: $0) }
    switch try await stage.start(files.text([files.firstText, files.secondText]), until: isEither) {
    case .failure(let failure): return .failed(failure.words)
    case .success(let started): texts = started.processID
    }
    if let problem = try await startOther() { return .failed(problem) }

    let app: Told
    switch try await stage.change("Change of app", by: { await stage.bringToFront(texts) }, until: isEither) {
    case .failed(let reason): return .failed(reason)
    case .told(let told): app = told
    }
    let next = first.isNamed(by: app.window) ? second : first
    let window: Told
    switch try await stage.change(
      "Change of window", by: { await stage.raiseOtherWindow(texts) }, until: next.isNamed)
    {
    case .failed(let reason): return .failed(reason)
    case .told(let told): window = told
    }
    let title: Told
    switch try await stage.change(
      "Change of title",
      by: {
        _ = try files.rename(next.path)
        return true
      }, until: { $0.title?.contains("renamed") ?? false })
    {
    case .failed(let reason): return .failed(reason)
    case .told(let told): title = told
    }
    return .passed(
      "Told after \(app.milliseconds) ms for the app, \(window.milliseconds) ms for the window "
        + "and \(title.milliseconds) ms for the title. The titles are in the recording")
  }

  private func follow(_ launch: AppLaunch) async throws -> Finding {
    let isReadable: (ShownWindow) -> Bool = {
      $0.app == launch.app.bundleIdentifier && $0.title != nil && $0.document != nil
    }
    let processID: Int32
    switch try await stage.start(launch, until: isReadable) {
    case .failure(let failure): return .failed(failure.words)
    case .success(let started): processID = started.processID
    }
    if let problem = try await startOther() { return .failed(problem) }

    let app: Told
    switch try await stage.change("Change of app", by: { await stage.bringToFront(processID) }, until: isReadable) {
    case .failed(let reason): return .failed(reason)
    case .told(let told): app = told
    }
    return .passed("Told after \(app.milliseconds) ms for the app. The title is in the recording")
  }

  private func startOther() async throws -> String? {
    let other = document(files.otherText)
    switch try await stage.start(files.text([files.otherText]), until: other.isNamed) {
    case .failure(let failure): return "\(ProofApp.textEdit.name), the app to change from: \(failure.words)"
    case .success(let started):
      return other.problem(in: started.sighting.window).map {
        "\(ProofApp.textEdit.name), the app to change from: \($0)"
      }
    }
  }

  private func document(_ path: String) -> ExpectedDocument { ExpectedDocument(path: path) }
}
