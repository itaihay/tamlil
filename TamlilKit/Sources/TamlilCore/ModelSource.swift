import Foundation

/// Bring the files of models over Wi-Fi, and tell when there is Wi-Fi.
///
/// This is the seam between a `ModelDownload` and the network.
public protocol ModelSource: Sendable {
  /// Return what is at `address` from the byte at `offset` on, as it arrives. It ends with
  /// an error if the connection is lost.
  ///
  /// None of it may come over a cellular connection, even if the phone changes to one
  /// meanwhile.
  func bytes(at address: URL, from offset: Int64) -> AsyncThrowingStream<Data, any Error>

  /// Whether the phone is on Wi-Fi, now and each time its connection changes.
  ///
  /// A personal hotspot is not Wi-Fi here, since someone's cellular plan pays for it.
  func isOnWiFi() -> AsyncStream<Bool>
}
