import SwiftUI
import TamlilCore

/// State where the speech model stands, as the app's one screen for now.
struct ModelStatusScreen: View {
  let status: ModelStatus

  var body: some View {
    Text(status.message)
      .multilineTextAlignment(.center)
      .padding()
  }
}

#Preview("Loaded") {
  ModelStatusScreen(status: .loaded)
}

#Preview("Failed") {
  ModelStatusScreen(status: .failed)
}
