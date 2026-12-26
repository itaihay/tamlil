import Foundation
import Network
import TamlilCore

/// Bring the files of models from the internet.
struct NetworkModelSource: ModelSource {
  func bytes(
    at address: URL, from offset: Int64, allowingCellular: Bool
  ) -> AsyncThrowingStream<Data, any Error> {
    AsyncThrowingStream { continuation in
      var request = URLRequest(url: address)
      // A personal hotspot is expensive too, and someone's cellular plan pays for it.
      request.allowsCellularAccess = allowingCellular
      request.allowsExpensiveNetworkAccess = allowingCellular
      request.cachePolicy = .reloadIgnoringLocalCacheData
      // A compressed file has other bytes than those that are counted and checked.
      request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
      if offset > 0 { request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
      let task = Self.session.dataTask(with: request)
      task.delegate = Receiver(continuation, skipping: offset)
      continuation.onTermination = { _ in task.cancel() }
      task.resume()
    }
  }

  func connections() -> AsyncStream<Connection> {
    AsyncStream { continuation in
      let monitor = NWPathMonitor()
      monitor.pathUpdateHandler = { path in
        continuation.yield(
          path.status != .satisfied ? .none : path.isExpensive ? .cellular : .wiFi)
      }
      continuation.onTermination = { _ in monitor.cancel() }
      monitor.start(queue: DispatchQueue(label: "connections"))
    }
  }

  private static let session = URLSession(configuration: .ephemeral)
}

/// Pass on what one request brings.
private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
  /// The answer was not the file.
  struct Refused: Error {}

  private let continuation: AsyncThrowingStream<Data, any Error>.Continuation

  /// How many bytes to drop, if the server sends all of the file though not all was asked
  /// for. Only the session's own queue touches it.
  private var skipping: Int64

  init(_ continuation: AsyncThrowingStream<Data, any Error>.Continuation, skipping: Int64) {
    self.continuation = continuation
    self.skipping = skipping
  }

  func urlSession(
    _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
  ) {
    switch (response as? HTTPURLResponse)?.statusCode {
    case 206: skipping = 0
    case 200: break
    default:
      continuation.finish(throwing: Refused())
      return completionHandler(.cancel)
    }
    completionHandler(.allow)
  }

  func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
    let dropped = Int(min(skipping, Int64(data.count)))
    skipping -= Int64(dropped)
    if dropped < data.count { continuation.yield(Data(data.dropFirst(dropped))) }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?
  ) {
    continuation.finish(throwing: error)
  }
}
