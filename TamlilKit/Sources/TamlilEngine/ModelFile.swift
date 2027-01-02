#if os(iOS)
/// Name each file that the engine needs from `Tamlil/Model`, which the build copies into the app.
///
/// This is the only list of them, and the engine finds its files by these cases alone.
/// `scripts/check-model-files.sh` reads the names from this source, to stop a build that lacks one,
/// so each case has a line of its own with its name written out.
public enum ModelFile: String, CaseIterable, Sendable {
  case encoder = "encoder.int8.onnx"
  case decoder = "decoder.int8.onnx"
  case joiner = "joiner.int8.onnx"
  case tokens = "tokens.txt"

  /// The pieces that the speech model writes words in, each with how likely it is, by which words
  /// that help are taken apart. `scripts/fetch-model.sh` makes it from `bpe.model`.
  case vocabulary = "bpe.vocab"

  case speakerSegmentation = "speaker-segmentation.int8.onnx"
  case speakerEmbedding = "speaker-embedding.onnx"

  /// What the streaming speech model is loaded from.
  static let speech: [ModelFile] = [.encoder, .decoder, .joiner, .tokens, .vocabulary]
}
#endif
