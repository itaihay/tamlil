import SwiftUI
import TamlilCore
import TamlilEngine

/// Say what Tamlil is made of: that it works on the phone alone, where Shortcuts
/// finds its Action, which models it uses, with the credit that their
/// licences require and how each stands, and which typeface it sets Transcripts in.
struct AboutScreen: View {
  let loader: ModelLoader<Transcriber<SpeechModel>>

  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(SummaryModels.self) private var summaryModels
  @Environment(SpeechModels.self) private var speechModels

  /// Where the face of the Transcripts comes from, with its authors and its licence. The
  /// licence is also in the bundle, beside the face, as it asks to be.
  private static let facePage = URL(string: "https://github.com/fontef/frankruhllibre")!

  /// The version of the app, as its Info.plist has it.
  private var version: String? {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
  }

  /// The one that is in use, or that will be once it is on the phone.
  private var summaryModel: ModelDownload { summaryModels.current ?? summaryModels.chosen }

  var body: some View {
    Form {
      Section {
        VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
          Text("Tamlil")
            .font(Theme.Style.openName)
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
          if let version {
            Text("Version \(version)")
              .font(Theme.Style.detail)
              .foregroundStyle(Theme.ink2)
          }
        }
        .listRowBackground(Color.clear)
      }
      Section {
        Label {
          // Said of Tamlil, as in the welcome, since the person may take both elsewhere.
          lines("On this phone only", detail: "Tamlil sends no recording or text to a server")
        } icon: {
          Image(systemName: "lock")
            .foregroundStyle(Theme.ink2)
            .accessibilityHidden(true)
        }
        .labelStyle(RowLabelStyle())
        .accessibilityElement(children: .combine)
        Link(destination: Self.shortcuts) {
          HStack(spacing: Theme.Distance.besideText) {
            Label {
              lines("Use Tamlil in Shortcuts", detail: "The Transcribe Recording action")
            } icon: {
              Image(systemName: "square.stack.3d.up")
                .foregroundStyle(Theme.blue)
            }
            .labelStyle(RowLabelStyle())
            .frame(maxWidth: .infinity, alignment: .leading)
            leavesTheApp
          }
        }
        .accessibilityHint("Opens Shortcuts")
      }
      .sheetCells()
      model(
        "Speech model", credit: .speechModel, status: loader.status.label,
        symbol: loader.status.symbol, isFailure: loader.status == .failed)
      if speechModels.isLargerChosen || speechModels.download.downloaded != nil {
        let state = speechModels.download.state
        model(
          "Larger speech model", credit: .largerSpeechModel, and: .voiceModel,
          status: state.label, symbol: state.symbol, isFailure: state.isFailure)
      }
      Section {
        link(to: .segmentationModel)
        link(to: .embeddingModel)
      } header: {
        Text("Speaker models")
          .foregroundStyle(Theme.ink2)
      }
      .sheetCells()
      model(
        "Summary model", credit: SummaryModelOption.option(for: summaryModel.model.id).credit,
        status: summaryModel.state.label, symbol: summaryModel.state.symbol,
        isFailure: summaryModel.state.isFailure)
      Section {
        Link(destination: Self.facePage) {
          HStack(spacing: Theme.Distance.besideText) {
            lines("Frank Ruhl Libre", detail: "SIL Open Font License 1.1")
              .frame(maxWidth: .infinity, alignment: .leading)
            leavesTheApp
          }
        }
        .accessibilityHint("Opens the typeface's page")
      } header: {
        Text("Typeface of the transcripts")
          .foregroundStyle(Theme.ink2)
      } footer: {
        Text("Copyright 2015 The Frank Ruhl Libre Project Authors")
          .foregroundStyle(Theme.ink2)
      }
      .sheetCells()
    }
    .sheetBackground()
    .noticesAtTop(isOnRaised: true)
    .playingAtBottom(isOnRaised: true)
    .navigationTitle("About")
    .navigationBarTitleDisplayMode(.inline)
  }

  /// Credit one of the models, with the `other` it works with if there is one, and say how it
  /// stands.
  private func model(
    _ title: String, credit: ModelCredit, and other: ModelCredit? = nil, status: String,
    symbol: String, isFailure: Bool
  ) -> some View {
    Section {
      link(to: credit)
      if let other { link(to: other) }
      row(status: status, symbol: symbol, isFailure: isFailure)
    } header: {
      Text(title)
        .foregroundStyle(Theme.ink2)
    }
    .sheetCells()
  }

  /// Name a model and its licence, and lead to its page.
  private func link(to credit: ModelCredit) -> some View {
    Link(destination: credit.page) {
      HStack(spacing: Theme.Distance.besideText) {
        lines(credit.name, detail: credit.licence)
          .frame(maxWidth: .infinity, alignment: .leading)
        leavesTheApp
      }
    }
    .accessibilityHint("Opens the model's page")
  }

  /// Say how a model stands.
  ///
  /// Not with the system's `LabeledContent`, which makes the row far too high with a symbol
  /// in it.
  private func row(status: String, symbol: String, isFailure: Bool) -> some View {
    let layout = typeSize.sideBySide(alignment: .firstTextBaseline)
    return layout {
      Text("Status")
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
      Label(status, systemImage: symbol)
        .labelStyle(CloseLabelStyle())
        .foregroundStyle(isFailure ? Theme.warning : Theme.ink2)
    }
    .font(Theme.Style.body)
    .accessibilityElement(children: .combine)
  }

  /// The Shortcuts app, by the address Apple documents for it. There is none for a
  /// single Action, so the row names the one to look for.
  static let shortcuts = URL(string: "shortcuts://")!

  /// The mark of a row that opens another app.
  private var leavesTheApp: some View {
    Image(systemName: "arrow.up.right.square")
      .foregroundStyle(Theme.blue)
      .accessibilityHidden(true)
  }

  private func lines(_ title: String, detail: String) -> some View {
    VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
      Text(title)
        .font(Theme.Style.body)
        .foregroundStyle(Theme.ink)
      Text(detail)
        .font(Theme.Style.small)
        .foregroundStyle(Theme.ink2)
    }
    .multilineTextAlignment(.leading)
  }
}

extension ModelStatus {
  /// The symbol beside the word for this status.
  fileprivate var symbol: String {
    switch self {
    case .loading: "hourglass"
    case .loaded: "checkmark"
    case .failed: "exclamationmark.triangle"
    }
  }
}
