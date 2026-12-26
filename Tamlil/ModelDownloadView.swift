import SwiftUI
import TamlilCore

/// Show where the download of the summary model stands, in place of what needs the model,
/// with what the person can do about it.
struct ModelDownloadView: View {
  let download: ModelDownload

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Distance.close) {
        Label {
          Text(download.state.label)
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
      if let offer {
        WideButton(title: offer.title, action: offer.action)
          .padding(Theme.Distance.inset)
          .background(Theme.raised)
      }
    }
  }

  private var explanation: String {
    let size = sizeText(Int(download.model.size))
    switch download.state {
    case .waitingForConnection:
      return "Tamlil needs a summary model of \(size), once. It downloads by itself when this "
        + "iPhone is online."
    case .waitingForWiFi:
      return "Tamlil needs a summary model of \(size), once. It downloads by itself on Wi-Fi, "
        + "or now over cellular."
    case .downloading:
      return "Tamlil needs a summary model of \(size), once. Keep Tamlil open until it is here. "
        + "If you leave, it goes on when you come back."
    case .failed(let failure): return failure.message
    case .done: return "Summaries are made on this iPhone."
    }
  }

  private var symbolColor: Color {
    switch download.state {
    case .downloading: Theme.violet
    case .failed: Theme.warning
    case .waitingForConnection, .waitingForWiFi, .done: Theme.ink2
    }
  }

  /// What the person can do, if anything.
  private var offer: (title: String, action: () -> Void)? {
    switch download.state {
    case .waitingForWiFi: ("Download Over Cellular", { download.allowCellular() })
    case .failed: ("Try Again", { download.retry() })
    case .waitingForConnection, .downloading, .done: nil
    }
  }
}

extension ModelDownloadState {
  /// Where it stands in a few words.
  var label: String {
    switch self {
    case .waitingForConnection: "Waiting for a connection"
    case .waitingForWiFi: "Waiting for Wi-Fi"
    case .downloading(let fraction): "Downloading, \(percentageText(fraction))"
    case .failed: "Not downloaded"
    case .done: "Downloaded"
    }
  }

  var symbol: String {
    switch self {
    case .waitingForConnection: "wifi.slash"
    case .waitingForWiFi: "wifi"
    case .downloading: "arrow.down.circle"
    case .failed: "exclamationmark.triangle"
    case .done: "checkmark"
    }
  }

  var isFailure: Bool { if case .failed = self { true } else { false } }
}

extension View {
  /// Ask whether the summary model may be downloaded over cellular, once it would have to.
  func askingForCellular(_ download: ModelDownload) -> some View {
    alert(
      "Download over cellular?",
      // Only an answer ends the question, and either of them does.
      isPresented: Binding(get: { download.asksForCellular }, set: { _ in })
    ) {
      Button("Download Now") { download.allowCellular() }
      Button("Wait for Wi-Fi", role: .cancel) { download.leaveForWiFi() }
    } message: {
      Text(
        "Tamlil summarizes recordings with a model of \(sizeText(Int(download.model.size))), "
          + "which it downloads once.")
    }
  }
}
