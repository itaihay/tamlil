import Foundation

/// Bring the files of models, and tell how the phone is connected.
///
/// This is the seam between a `ModelDownload` and the network.
public protocol ModelSource: Sendable {
  /// Return what is at `address` from the byte at `offset` on, as it arrives. It ends with
  /// an error if the connection is lost.
  ///
  /// Unless `allowingCellular`, none of it may come over a cellular connection, even if the
  /// phone changes to one meanwhile.
  func bytes(
    at address: URL, from offset: Int64, allowingCellular: Bool
  ) -> AsyncThrowingStream<Data, any Error>

  /// How the phone is connected, now and each time that changes.
  func connections() -> AsyncStream<Connection>
}

/// Say how the phone is connected to the internet.
public enum Connection: Sendable {
  case none
  case wiFi

  /// Any connection that costs by the byte, which a personal hotspot does too.
  case cellular
}
