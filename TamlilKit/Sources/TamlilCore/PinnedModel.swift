import Foundation

/// Name the exact files of a model that is downloaded: which ones, from one commit of a
/// Hugging Face repository, and what each has to hold.
public struct PinnedModel: Codable, Equatable, Sendable {
  public struct File: Codable, Equatable, Sendable {
    /// Where it is in the repository.
    public let path: String

    /// Its length in bytes.
    public let size: Int64

    /// The SHA-256 of what it holds, in lowercase hexadecimal.
    public let sha256: String

    public init(path: String, size: Int64, sha256: String) {
      self.path = path
      self.size = size
      self.sha256 = sha256
    }

    /// What it is called on the phone.
    public var name: String { path.split(separator: "/").last.map(String.init) ?? path }
  }

  public let id: ModelID

  /// Its files, no two of the same name.
  public let files: [File]

  public init(id: ModelID, files: [File]) {
    self.id = id
    self.files = files
  }

  /// The length of all its files in bytes.
  public var size: Int64 { files.reduce(0) { $0 + $1.size } }

  /// Return where `file` is downloaded from.
  func address(of file: File) -> URL {
    URL(string: "https://huggingface.co")!
      .appending(path: "\(id.repository)/resolve/\(id.commit)/\(file.path)")
  }

  /// The name of the folder that holds its files, unlike that of any other model.
  var folderName: String {
    "\(id.repository) \(id.commit) \(id.variant)".replacing("/", with: " ")
  }
}

/// A model that is on the phone whole.
public struct DownloadedModel: Equatable, Sendable {
  public let id: ModelID

  /// The folder its files are in.
  public let directory: URL
}
