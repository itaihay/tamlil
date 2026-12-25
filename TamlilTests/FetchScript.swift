import Foundation

/// Read what `scripts/fetch-model.sh` pins, which decides the model the app
/// carries, so that tests can hold the app's own statements to it.
enum FetchScript {
  /// Return the script's text, read from the checkout the app is built from.
  static func text() throws -> String {
    let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    return try String(
      contentsOf: root.appending(path: "scripts/fetch-model.sh"), encoding: .utf8)
  }

  /// Return the value of the shell assignment `readonly <name>="<value>"`,
  /// or `nil` when the script holds no such line.
  static func setting(_ name: String) throws -> String? {
    try text().split(separator: "\n")
      .first { $0.hasPrefix("readonly \(name)=") }?
      .split(separator: "\"")
      .dropFirst().first
      .map(String.init)
  }
}
