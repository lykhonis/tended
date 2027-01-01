import Foundation
import Testing
import TrackerCore
import TrackerReport
import TrackerSetup
import TrackerStore
import TrackerTestSupport

@testable import TrackerApp

struct FakeSkillInstaller: SkillInstalling {
  func plan(skillBody: String?) async throws -> InstallPlan { FakeInstaller.samplePlan }
  func skillState(body: String) async throws -> SkillState { .notInstalled }
}

extension AppServices {
  static let samplePaths = ConfigPaths(
    config: "/config/tended-dev/config.yaml", schema: "/config/tended-dev/config.schema.json",
    status: "/config/tended-dev/status.yaml", guide: "/config/tended-dev/README.md")

  @MainActor static func sample(
    _ bench: HealthBench, config: any ConfigServing = FakeConfigService(),
    importer: FakeHistoryImporter = FakeHistoryImporter(),
    calculation: any CalculationLoading = PreviewRecords(), corrections: any CorrectionStoring = PreviewRecords(),
    readSpool: @escaping @Sendable () async throws -> Void = {},
    watchPresence: @escaping @Sendable () async throws -> Void = {}
  ) -> AppServices {
    let records = PreviewRecords()
    return AppServices(
      store: bench.store, installer: bench.installer, spoolStatus: { [spool = bench.spool] in spool.value },
      opencodeProcess: { 100 }, activity: bench.activity, readSpool: readSpool, watchPresence: watchPresence,
      config: config, calculation: calculation, corrections: corrections, imports: records, snapshots: records,
      importer: importer, reports: ReportService(calculation: records, snapshots: records),
      skills: FakeSkillInstaller(), configPaths: samplePaths, productName: "Tended Dev")
  }
}

@MainActor @Suite struct RunningAppTests {
  @Test func theServicesKeepThePathOfTheConfigurationFile() {
    #expect(AppServices.sample(HealthBench()).configFile == AppServices.samplePaths.config)
  }

  @Test func itsStartIsThatOfTheServiceItHolds() async {
    let config = FakeConfigService()
    let running = RunningApp(services: .sample(HealthBench(), config: config), now: { 0 })
    #expect(config.calls.isEmpty && !running.notice.isUnseen && running.configStart.failure == nil)
    await running.configStart.start()
    #expect(config.calls == [.start])
  }

  @Test func itsModelsOfTodayAreMadeFromTheServicesItHolds() async throws {
    let database = try TrackerDatabase(path: ":memory:")
    let store = CorrectionStore(database: database)
    let running = RunningApp(
      services: .sample(HealthBench(), calculation: CalculationLoader(database: database), corrections: store),
      now: { InventedDay.at("12:00") })
    running.today.appeared()
    await until { running.today.input != nil }
    #expect(running.today.input?.now == InventedDay.at("12:00") && running.today.input?.corrections == [])
    let correction = running.actions.exclusion(of: .session("ses-a"))
    #expect(correction.createdAt == InventedDay.at("12:00"))
    try await running.actions.store(correction)
    #expect(try store.corrections() == [correction])
    running.today.disappeared()
  }

  @Test func theSkillIsTheGuideForTheFilesOfTheApp() {
    let body = AppServices.sample(HealthBench()).skillBody
    #expect(body == Config.guide(paths: AppServices.samplePaths, productName: "Tended Dev"))
  }

  @Test func theServicesGetTheNameOfTheBundleAndAFailedSideWorkIsReported() throws {
    let launch = try String(
      contentsOf: Repository.macApp.appending(path: "Sources/TrackerAppMain/Launch.swift"), encoding: .utf8)
    let names = launch.matches(of: /productName: (\w+)/).map { String($0.output.1) }
    #expect(names == ["name", "name", "name"])
    #expect(launch.contains("onSideWork: activity.report"))
    #expect(launch.contains(#"object(forInfoDictionaryKey: "CFBundleName")"#))
  }
}
