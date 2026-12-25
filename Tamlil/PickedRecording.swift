import Foundation
import TamlilCore

/// Hold a Recording the person picked from Files, and the permission to read
/// it, for as long as anything holds on to this.
///
/// Such a file lies outside the app's sandbox, and the person may take their
/// time over the options before it is read. Tying the permission to the
/// object's lifetime gives it back whichever way the file is dealt with.
final class PickedRecording: Sendable {
  let file: URL

  private let isScoped: Bool

  /// The name its Entry gets.
  var name: String { Entry.firstName(for: file) }

  /// Take over `file`, as soon as the files picker hands it over.
  init(_ file: URL) {
    self.file = file
    isScoped = file.startAccessingSecurityScopedResource()
  }

  deinit {
    if isScoped { file.stopAccessingSecurityScopedResource() }
  }
}
