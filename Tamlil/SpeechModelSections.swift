import SwiftUI
import TamlilCore

/// Let the person choose which model transcribes, in Settings, and delete the larger one while
/// it is not in use.
struct SpeechModelSections: View {
  @Environment(SpeechModels.self) private var models

  @State private var isConfirmingDeletion = false

  private var download: ModelDownload { models.download }
  private var size: String { sizeText(Int(download.model.size)) }

  var body: some View {
    Section {
      ModelRow(
        name: SpeechModelOption.builtIn.name, detail: SpeechModelOption.builtIn.strength,
        state: nil, isChosen: !models.isLargerChosen
      ) {
        models.chooseBuiltIn()
      }
    } header: {
      Text("Speech model")
        .foregroundStyle(Theme.ink2)
    }
    .sheetCells()
    Section {
      ModelRow(
        name: SpeechModelOption.larger.name,
        detail: "\(SpeechModelOption.larger.strength), \(size)", state: download.state,
        isChosen: models.isLargerChosen
      ) {
        models.chooseLarger()
      }
      actions
    } footer: {
      Text(explanation)
        .foregroundStyle(Theme.ink2)
    }
    .sheetCells()
    .alert("Delete \(SpeechModelOption.larger.name)?", isPresented: $isConfirmingDeletion) {
      Button("Delete", role: .destructive) { models.delete() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(
        "This frees \(size) on this iPhone. The transcripts you have stay, and you can download "
          + "the model again.")
    }
  }

  /// Offer what can be done about the larger model, if anything.
  @ViewBuilder private var actions: some View {
    if models.canDelete {
      Button("Delete from This iPhone", role: .destructive) { isConfirmingDeletion = true }
        .foregroundStyle(Theme.danger)
        .accessibilityLabel("Delete \(SpeechModelOption.larger.name) from this iPhone")
    } else if models.isLargerChosen {
      switch download.state {
      case .missing: Button("Download") { download.download() }
      case .failed: Button("Try Again") { download.retry() }
      case .waitingForWiFi, .downloading, .done: EmptyView()
      }
      if download.downloaded == nil, download.state != .missing {
        Button("Cancel Download", role: .destructive) { models.chooseBuiltIn() }
          .foregroundStyle(Theme.danger)
      }
    }
  }

  /// Say what choosing does, and which model is used until the larger one is there.
  private var explanation: String {
    let rule =
      "Used for what you transcribe from now on. A recording that has a transcript can be "
      + "transcribed again from its page once both models are on this iPhone. The larger one is "
      + "downloaded when you choose it, on \(wiFi) only."
    guard models.isLargerChosen, download.downloaded == nil else { return rule }
    return "Until \(SpeechModelOption.larger.name) is on this iPhone, recordings are transcribed "
      + "with \(SpeechModelOption.builtIn.name). " + rule
  }
}
