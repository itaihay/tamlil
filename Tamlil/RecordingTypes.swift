import UniformTypeIdentifiers

extension UTType {
  /// An Ogg file with audio in it, such as a voice message downloaded from WhatsApp. The
  /// system gives this type to files that end in `opus`, `ogg` and `oga`, whatever the codec.
  static let oggFile = UTType(importedAs: "org.xiph.ogg-audio")

  /// The files that can be picked as a Recording. `CFBundleDocumentTypes` in Info.plist
  /// offers Tamlil for the same ones in the share sheet.
  static let recordings: [UTType] = [.mpeg4Audio, .mp3, .wav, .oggFile]
}
