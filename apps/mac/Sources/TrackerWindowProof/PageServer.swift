import Foundation
import Network
import Synchronization

enum PageServerState: Equatable {
  case ready(port: UInt16)
  case failed(String)
}

protocol PageServing: Sendable {
  func start() async -> PageServerState
  func stop()
}

final class PageServer: PageServing {
  private static let largestHead = 16_384
  private static let noReason = "The pages could not be served"

  private let port: UInt16
  private let queue = DispatchQueue(label: "page-server")
  private let running = Mutex<NWListener?>(nil)

  init(port: UInt16 = ProofPage.port) { self.port = port }

  func start() async -> PageServerState {
    if let port = running.withLock({ $0?.port?.rawValue }) { return .ready(port: port) }
    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(integerLiteral: port))
    let listener: NWListener
    do {
      listener = try NWListener(using: parameters)
    } catch {
      return .failed(words(for: error))
    }
    let queue = queue
    listener.newConnectionHandler = { connection in
      connection.start(queue: queue)
      Self.answer(connection, after: Data(), on: queue)
    }
    let (states, continuation) = AsyncStream.makeStream(of: NWListener.State.self)
    listener.stateUpdateHandler = { continuation.yield($0) }
    listener.start(queue: queue)
    for await state in states {
      switch state {
      case .ready:
        running.withLock { $0 = listener }
        return .ready(port: listener.port?.rawValue ?? port)
      case .failed(let error), .waiting(let error):
        listener.cancel()
        return .failed(words(for: error))
      default: continue
      }
    }
    listener.cancel()
    return .failed(Self.noReason)
  }

  func stop() {
    running.withLock { listener in
      listener?.cancel()
      listener = nil
    }
  }

  private func words(for error: any Error) -> String {
    if case .posix(.EADDRINUSE) = error as? NWError { return "Port \(port) is in use" }
    return "\(Self.noReason) (\(error.domainAndCode))"
  }

  private static func answer(_ connection: NWConnection, after received: Data, on queue: DispatchQueue) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: largestHead) { data, _, isComplete, error in
      let head = received + (data ?? Data())
      guard head.contains(Data("\r\n\r\n".utf8)) else {
        if isComplete || error != nil || head.count > largestHead {
          connection.cancel()
        } else {
          answer(connection, after: head, on: queue)
        }
        return
      }
      let answer = PageAnswer(to: String(decoding: head, as: UTF8.self))
      queue.asyncAfter(deadline: .now() + answer.delay / .seconds(1)) {
        connection.send(content: answer.data, completion: .contentProcessed { _ in letGoFirst(connection) })
      }
    }
  }

  // The side that closes first keeps the port busy for a while, so the browser is let go first.
  private static func letGoFirst(_ connection: NWConnection) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: largestHead) { _, _, _, _ in connection.cancel() }
  }
}
