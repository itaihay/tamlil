import SwiftUI
import TamlilCore

/// Let the person choose which model transcribes and which writes Summaries, and delete those
/// that are not in use.
struct SettingsScreen: View {
  @Environment(SummaryModels.self) private var models

  @State private var isConfirmingDeletion = false

  /// What the person was last asked about deleting. It outlasts the question, which would
  /// otherwise lose its name while it disappears.
  @State private var deletionCandidate: ModelDownload?

  var body: some View {
    Form {
      SpeechModelSections()
      ForEach(models.downloads, id: \.model.id) { download in
        let isFirst = download === models.downloads.first
        Section {
          ModelRow(
            name: name(of: download),
            detail: "\(option(of: download).strength), \(sizeText(Int(download.model.size)))",
            state: download.state, isChosen: download === models.chosen
          ) {
            models.choose(download)
          }
          actions(for: download)
        } header: {
          if isFirst {
            Text("Summary model")
              .foregroundStyle(Theme.ink2)
          }
        } footer: {
          if download === models.downloads.last {
            Text(explanation)
              .foregroundStyle(Theme.ink2)
          }
        }
        .sheetCells()
      }
    }
    .sheetBackground()
    .noticesAtTop(isOnRaised: true)
    .playingAtBottom(isOnRaised: true)
    .navigationTitle("Settings")
    .navigationBarTitleDisplayMode(.inline)
    .alert(
      "Delete \(deletionCandidate.map(name) ?? "")?", isPresented: $isConfirmingDeletion,
      presenting: deletionCandidate
    ) { download in
      Button("Delete", role: .destructive) { models.delete(download) }
      Button("Cancel", role: .cancel) {}
    } message: { download in
      Text(
        "This frees \(sizeText(Int(download.model.size))) on this iPhone. The summaries you "
          + "have stay, and you can download the model again.")
    }
  }

  private func option(of download: ModelDownload) -> SummaryModelOption {
    .option(for: download.model.id)
  }

  private func name(of download: ModelDownload) -> String { option(of: download).name }

  /// Offer what can be done about the model of `download`, if anything.
  @ViewBuilder private func actions(for download: ModelDownload) -> some View {
    if models.canDelete(download) {
      Button("Delete from This iPhone", role: .destructive) {
        deletionCandidate = download
        isConfirmingDeletion = true
      }
      .foregroundStyle(Theme.danger)
      .accessibilityLabel("Delete \(name(of: download)) from this iPhone")
    } else if download === models.chosen {
      switch download.state {
      case .missing: Button("Download") { download.download() }
      case .failed: Button("Try Again") { download.retry() }
      case .waitingForWiFi, .downloading, .done: EmptyView()
      }
      if download.downloaded == nil, download.state != .missing {
        Button("Cancel Download", role: .destructive) { models.cancelDownload() }
          .foregroundStyle(Theme.danger)
      }
    }
  }

  /// Say what choosing does, and which model is used until the chosen one is there.
  private var explanation: String {
    let rule =
      "A model that isn't on this iPhone is downloaded when you choose it, on \(wiFi) only. "
      + "Both can stay on this iPhone."
    guard let current = models.current, current !== models.chosen else { return rule }
    return "Until \(name(of: models.chosen)) is on this iPhone, summaries are written with "
      + "\(name(of: current)). " + rule
  }
}

/// Show one model to choose, and whether it is the chosen one.
struct ModelRow: View {
  let name: String

  /// How it compares to the others, and how large it is.
  let detail: String

  /// Where its download stands, or `nil` for one that needs none.
  let state: ModelDownloadState?

  let isChosen: Bool
  let choose: () -> Void

  var body: some View {
    Button(action: choose) {
      VStack(alignment: .leading, spacing: Theme.Distance.close) {
        HStack(spacing: Theme.Distance.besideText) {
          VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
            Text(name)
              .font(Theme.Style.body)
              .foregroundStyle(Theme.ink)
            Text(detail)
              .font(Theme.Style.small)
              .foregroundStyle(Theme.ink2)
            if let state {
              Label(state.label, systemImage: state.symbol)
                .labelStyle(CloseLabelStyle())
                .font(Theme.Style.small)
                .foregroundStyle(state.isFailure ? Theme.warning : Theme.ink2)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "checkmark")
            .font(Theme.Style.entryName)
            .foregroundStyle(Theme.blue)
            .opacity(isChosen ? 1 : 0)
            .accessibilityHidden(true)
        }
        if case .downloading(let fraction) = state {
          ProgressBar(fraction: fraction)
        }
        if case .failed(let failure) = state {
          Text(failure.message)
            .font(Theme.Style.small)
            .foregroundStyle(Theme.ink2)
        }
      }
      .multilineTextAlignment(.leading)
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    // Choosing it again would only start a download, which has a button of its own.
    .allowsHitTesting(!isChosen)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isChosen ? .isSelected : [])
  }
}
