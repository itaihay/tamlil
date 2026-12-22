import SwiftUI
import TamlilCore

/// State where the speech model stands, while there is no model to
/// transcribe with.
struct ModelStatusScreen: View {
  let status: ModelStatus

  var body: some View {
    Text(status.message)
      .multilineTextAlignment(.center)
      .padding()
  }
}

#Preview("Loading") {
  ModelStatusScreen(status: .loading)
}

#Preview("Failed") {
  ModelStatusScreen(status: .failed)
}
