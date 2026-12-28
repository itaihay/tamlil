import CoreTransferable
import TamlilCore

/// Let a share sheet take the file. It is written only once an app asks for it.
extension TranscriptFile: @retroactive Transferable {
  public static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(exportedContentType: .plainText) { file in
      let folder = URL.temporaryDirectory.appending(path: "Shared Transcript")
      return SentTransferredFile(try file.write(in: folder))
    }
    .suggestedFileName { $0.name }
  }
}
