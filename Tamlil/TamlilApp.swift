import SwiftUI
import TamlilCore
import TamlilEngine

/// Load the bundled speech model at launch, then offer to transcribe a
/// Recording with it, or say that it could not be loaded, crediting the
/// model throughout.
@main
struct TamlilApp: App {
  /// The one transcriber for the whole app: Transcriptions run one at a
  /// time only among those requested of the same transcriber.
  @State private var loader = ModelLoader { try Transcriber(recognizer: SpeechModel.bundled()) }

  var body: some Scene {
    WindowGroup {
      VStack(spacing: 0) {
        Group {
          if let transcriber = loader.model {
            RecordingScreen(transcriber: transcriber)
          } else {
            ModelStatusScreen(status: loader.status)
          }
        }
        .frame(maxHeight: .infinity)

        credit
      }
      .task { await loader.load() }
    }
  }

  /// Credit the speech model the app carries, as its CC-BY-4.0 licence
  /// requires.
  ///
  /// It sits above the screens rather than inside one, because the app
  /// ships the model whether or not it manages to load it.
  private var credit: some View {
    Link(ModelCredit.speechModel.notice, destination: ModelCredit.speechModel.page)
      .font(.footnote)
      .multilineTextAlignment(.center)
      .padding([.horizontal, .bottom])
  }
}
