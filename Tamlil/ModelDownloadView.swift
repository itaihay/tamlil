import SwiftUI
import TamlilCore

/// Offer to download the chosen summary model, in place of what needs it, and show how the download
/// is getting on.
struct ModelDownloadView: View {
  let models: SummaryModels

  private var download: ModelDownload { models.chosen }

  /// A button for something the person can do.
  private struct Offer {
    let title: String
    let action: () -> Void
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Distance.close) {
        Label {
          Text(title)
            .foregroundStyle(Theme.ink)
        } icon: {
          Image(systemName: download.state.symbol)
            .foregroundStyle(symbolColor)
        }
        .labelStyle(RowLabelStyle())
        .font(Theme.Style.entryName)
        if case .downloading(let fraction) = download.state {
          ProgressBar(fraction: fraction)
        }
        Text(explanation)
          .font(Theme.Style.body)
          .foregroundStyle(Theme.ink2)
      }
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      .padding(Theme.Distance.pageMargin)
    }
    .safeAreaInset(edge: .bottom) {
      VStack(spacing: Theme.Distance.close) {
        if let mainOffer {
          WideButton(title: mainOffer.title, action: mainOffer.action)
        }
        if download.state != .missing {
          cancelButton
        }
      }
      .frame(maxWidth: .infinity)
      .padding(Theme.Distance.inset)
      .background(Theme.raised)
    }
  }

  private var title: String {
    download.state == .missing ? "Download the summary model?" : download.state.label
  }

  private var explanation: String {
    let size = sizeText(Int(download.model.size))
    switch download.state {
    case .missing:
      return modelText(size: size)
    case .waitingForWiFi:
      return "The \(size) model downloads by itself once this iPhone is on \(wiFi) and Tamlil is "
        + "open. A personal hotspot doesn't count."
    case .downloading:
      return "The model is \(size). The download goes on when you leave Tamlil. If it is cut "
        + "off, it goes on when you come back."
    case .failed(let failure): return failure.message
    case .done: return "Summaries are made on this iPhone."
    }
  }

  private var symbolColor: Color {
    switch download.state {
    case .downloading: Theme.violet
    case .failed: Theme.warning
    case .missing, .waitingForWiFi, .done: Theme.ink2
    }
  }

  /// What brings the model here, if that takes the person.
  private var mainOffer: Offer? {
    switch download.state {
    case .missing: Offer(title: "Download") { download.download() }
    case .failed: Offer(title: "Try Again") { download.retry() }
    case .waitingForWiFi, .downloading, .done: nil
    }
  }

  private var cancelButton: some View {
    Button(role: .destructive) {
      models.cancelDownload()
    } label: {
      BarButtonLabel(title: "Cancel Download", symbol: "xmark", color: Theme.danger)
        .frame(minHeight: Theme.Distance.touchTarget)
    }
    .buttonStyle(.bordered)
    .tint(Theme.danger)
  }
}

/// Say what the summary model is for, and that it is `size` large.
private func modelText(size: String) -> String {
  "Tamlil writes summaries on this iPhone, with a model of \(size). It is downloaded once, on "
    + "\(wiFi) only, and needs no internet after that."
}

/// "Wi-Fi" within a sentence, which would otherwise be broken at its hyphen.
let wiFi = "Wi\u{2060}-\u{2060}Fi"

extension ModelDownloadState {
  /// Where it stands in a few words.
  var label: String {
    switch self {
    case .missing: "Not downloaded"
    case .waitingForWiFi: "Waiting for Wi-Fi"
    case .downloading(let fraction): "Downloading, \(percentageText(fraction))"
    case .failed: "Download stopped"
    case .done: "Downloaded"
    }
  }

  var symbol: String {
    switch self {
    case .missing: "arrow.down.circle"
    case .waitingForWiFi: "wifi"
    case .downloading: "arrow.down.circle"
    case .failed: "exclamationmark.triangle"
    case .done: "checkmark"
    }
  }

  var isFailure: Bool { if case .failed = self { true } else { false } }
}

extension View {
  /// Ask once whether to download the summary model, when the app is first open. The person
  /// can refuse, and finds the same offer behind the Summary button.
  func askingToDownload(_ download: ModelDownload) -> some View {
    alert(
      "Download the summary model?",
      // Only an answer ends the question, and either of them does.
      isPresented: Binding(get: { download.isFirstQuestionDue }, set: { _ in })
    ) {
      Button("Download") { download.download() }
      Button("Not Now", role: .cancel) { download.refuse() }
    } message: {
      Text(
        modelText(size: sizeText(Int(download.model.size)))
          + " You can also download it later, with the Summary button of a transcript.")
    }
  }
}
