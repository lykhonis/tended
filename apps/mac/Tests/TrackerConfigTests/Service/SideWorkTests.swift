import Foundation
import Synchronization
import Testing
import TrackerConfig
import TrackerCore

@Suite struct SideWorkTests {
  private enum Outcome: Equatable { case success, failure }

  private struct Told: Equatable {
    let work: ConfigSideWork
    let outcome: Outcome
  }

  private final class Record: Sendable {
    private let told = Mutex<[Told]>([])
    func add(_ work: ConfigSideWork, _ result: Result<Void, any Error>) {
      let outcome: Outcome
      switch result {
      case .success: outcome = .success
      case .failure: outcome = .failure
      }
      told.withLock { $0.append(Told(work: work, outcome: outcome)) }
    }
    func outcomes(of work: ConfigSideWork) -> [Outcome] {
      told.withLock { $0.filter { $0.work == work }.map(\.outcome) }
    }
    var all: [Told] { told.withLock { $0 } }
  }

  private static let first = handText(rate: "100")
  private static let second = appText(sample(rate: 110))

  private func service(_ bench: ServiceBench, _ record: Record, failures: ServiceBench.Failures? = nil)
    -> ConfigService
  {
    let power = Power()
    return ConfigService(
      store: bench.store.connection(power), files: bench.disk.connection(power), productName: "Example",
      now: { [clock = bench.clock] in clock.now }, timeZone: { [zone = bench.zone] in zone.value },
      wait: { [clock = bench.clock] duration in try await clock.wait(duration) },
      onFailure: { failures?.add($0) },
      onSideWork: { record.add($0, $1) })
  }

  private func bench(file: String? = first, kept: String? = first) throws -> ServiceBench {
    try ServiceBench([(sample(rate: 100), Self.first)], file: file, kept: kept)
  }

  @Test func aStatusThatCannotBeWrittenIsToldAndTriedAtTheNextLookThatShowsSomething() async throws {
    let bench = try bench()
    let record = Record()
    let failures = ServiceBench.Failures()
    let service = service(bench, record, failures: failures)
    bench.disk.fail([.status])
    bench.disk.save(handText(rate: "110.00"))
    try await service.look()
    #expect(record.outcomes(of: .status) == [.failure])
    #expect(failures.all.count == 1)
    bench.disk.fail([])
    bench.disk.save(handText(rate: "120.00"))
    try await service.look()
    #expect(record.outcomes(of: .status) == [.failure, .success])
    #expect(failures.all.count == 1)
  }

  @Test func aLookThatChangesNothingTellsNothingOfTheStatus() async throws {
    let bench = try bench()
    let record = Record()
    let service = service(bench, record)
    bench.disk.save(handText(rate: "110.00"))
    try await service.look()
    #expect(record.outcomes(of: .status) == [.success])
    try await service.look()
    #expect(record.outcomes(of: .status) == [.success])
  }

  @Test(arguments: [ConfigFile.schema, .guide])
  func aSideFileThatCannotBeWrittenAtStartIsToldAndTriedAtEachLookUntilItWorks(file: ConfigFile) async throws {
    let work: ConfigSideWork = file == .schema ? .schema : .guide
    let bench = try bench()
    let record = Record()
    let failures = ServiceBench.Failures()
    let service = service(bench, record, failures: failures)
    bench.disk.fail([file])
    try await service.start()
    await bench.settle(service)
    #expect(record.outcomes(of: work) == [.failure])
    #expect(failures.all.count == 1)
    try await service.look()
    #expect(record.outcomes(of: work) == [.failure, .failure])
    bench.disk.fail([])
    try await service.look()
    #expect(record.outcomes(of: work) == [.failure, .failure, .success])
    #expect(bench.disk.writes.filter { $0.file == file }.count == 1)
    try await service.look()
    #expect(record.outcomes(of: work) == [.failure, .failure, .success])
    #expect(bench.disk.writes.filter { $0.file == file }.count == 1)
  }

  @Test func aSideFileIsTriedAgainAlsoWhenTheLookFails() async throws {
    let bench = try bench()
    let record = Record()
    let service = service(bench, record)
    bench.disk.fail([.schema])
    try await service.start()
    await bench.settle(service)
    bench.disk.fail([])
    bench.store.fail([.read])
    await #expect(throws: StoreFailure.self) { try await service.look() }
    #expect(record.outcomes(of: .schema) == [.failure, .success])
  }

  @Test func aRestoreTriesAFailedSideFileAgain() async throws {
    let bench = try bench()
    let record = Record()
    let service = service(bench, record)
    bench.disk.fail([.guide])
    try await service.start()
    await bench.settle(service)
    bench.disk.fail([])
    #expect(try await service.restoreShownFile() == .restored(.version))
    #expect(record.outcomes(of: .guide) == [.failure, .success])
  }

  @Test func aSideFileThatHoldsItsTextIsASuccessAndIsNotWritten() async throws {
    let bench = try bench()
    let record = Record()
    let earlier = service(bench, Record())
    try await earlier.start()
    await bench.settle(earlier)
    bench.disk.forgetWrites()
    try await service(bench, record).start()
    #expect(record.outcomes(of: .schema) == [.success])
    #expect(record.outcomes(of: .guide) == [.success])
    #expect(bench.disk.writes.filter { $0.file == .schema || $0.file == .guide }.isEmpty)
  }

  @Test(arguments: [true, false])
  func theKeptHashIsToldWhenItIsKept(refused: Bool) async throws {
    let bench = try ServiceBench(
      [(sample(rate: 100), Self.first), (sample(rate: 110), Self.second)], file: Self.second)
    let record = Record()
    let service = service(bench, record)
    bench.store.fail(refused ? [.keepHash] : [])
    try await service.look()
    #expect(record.outcomes(of: .keptHash) == [refused ? .failure : .success])
  }
}
