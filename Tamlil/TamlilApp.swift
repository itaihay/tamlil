import SwiftUI
import TamlilCore
import TamlilEngine

/// Load the bundled speech model at launch, then offer to transcribe a
/// Recording with it, or say that it could not be loaded, crediting the
/// model throughout.
@main
struct TamlilApp: App {
  /// The process's one loader, which the Shortcuts Action waits on too, so
  /// that the screen and the Action transcribe through the same transcriber.
  @State private var loader = SharedTranscriber.loader

  /// The Recordings other apps have shared, kept here rather than in the
  /// screen that transcribes them because sharing one can launch the app,
  /// and so precede that screen.
  @State private var sharedRecordings = SharedRecordings()

  var body: some Scene {
    WindowGroup {
      VStack(spacing: 0) {
        Group {
          if let transcriber = loader.model {
            RecordingScreen(transcriber: transcriber, sharedRecordings: sharedRecordings)
          } else {
            ModelStatusScreen(status: loader.status)
          }
        }
        .frame(maxHeight: .infinity)

        credit
      }
      .task { await loader.load() }
      .onOpenURL { sharedRecordings.receive($0) }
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
