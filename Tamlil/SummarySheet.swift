import SwiftUI
import TamlilCore
import TamlilEngine
import UIKit

/// Whose Summary a `SummarySheet` shows and has made.
@MainActor
enum SummarySource {
  case entry(Entry, in: Library<SpeechModel>)

  /// That of a shared Recording which is not in the Library.
  case unsaved(UnsavedSummary)

  var stage: SummaryStage {
    switch self {
    case .entry(let entry, _): entry.summaryStage
    case .unsaved(let unsaved): unsaved.stage
    }
  }

  var hasSummary: Bool {
    switch self {
    case .entry(let entry, _): entry.hasSummary
    case .unsaved(let unsaved): unsaved.summary != nil
    }
  }

  /// The Summary there is, which is read from disk for an Entry.
  var summary: Summary? {
    switch self {
    case .entry(let entry, let library): library.summary(of: entry.id)
    case .unsaved(let unsaved): unsaved.summary
    }
  }

  /// What is said while it is being made.
  var summarizing: Standing {
    switch self {
    case .entry: .summarizing
    case .unsaved: .summarizingUnsaved
    }
  }

  func summarize(description: String) {
    switch self {
    case .entry(let entry, let library):
      library.summarize(entry.id, description: description)
    case .unsaved(let unsaved): unsaved.summarize(description: description)
    }
  }

  func cancel() {
    switch self {
    case .entry(let entry, let library): library.cancelSummary(entry.id)
    case .unsaved(let unsaved): unsaved.cancel()
    }
  }
}

/// Show the Summary of a finished Transcript. Without one, or to make it again, ask first, and
/// then show how far it is and the text as it is written. While there is no model to write it,
/// offer to download that, and show how the download is getting on.
///
/// Closing the sheet leaves a Summary that is being made, or a download, to go on.
struct SummarySheet: View {
  let source: SummarySource

  /// The words to highlight in the Summary, if a search found them there.
  var words: SearchWords?

  /// Called when the person is done, or backs out.
  let close: () -> Void

  /// What the person writes of the Recording, for a Summary that is yet to be made.
  @State private var description = ""

  /// Whether the person is asked about making the Summary again.
  @State private var isAskingAgain = false

  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(ModelDownload.self) private var model

  var body: some View {
    NavigationStack {
      content
        .background(Theme.raised)
        .noticesAtTop(isOnRaised: true)
        .navigationBarTitleDisplayMode(.inline)
    }
    .presentationDetents(needsAllOfIt ? [.large] : [.medium, .large])
    .onChange(of: source.stage) { old, new in announce(new, after: old) }
    .onChange(of: model.state) { old, new in announce(new, after: old) }
  }

  /// Whether half a screen has no room for what there is to show.
  private var needsAllOfIt: Bool {
    source.hasSummary || typeSize.isAccessibilitySize || !(update?.text.isEmpty ?? true)
  }

  /// How far the Summary is that is being made, if one is.
  private var update: SummaryUpdate? {
    if case .making(let update) = source.stage { update } else { nil }
  }

  @ViewBuilder private var content: some View {
    if source.hasSummary, !isAskingAgain, let summary = source.summary {
      SummaryPage(summary: summary, words: words) {
        // The old one can be read until the new one takes its place.
        if source.stage.isUnderway {
          standing
          cancelButton
          Divider().overlay(Theme.line)
        } else if case .ended(let failure) = source.stage {
          FailureLabel(failure: failure)
          Divider().overlay(Theme.line)
        }
      }
      .navigationTitle("Summary")
      .toolbar {
        if !source.stage.isUnderway {
          ToolbarItem(placement: .topBarLeading) {
            Button("Summarize Again", systemImage: "arrow.clockwise") {
              description = summary.description ?? ""
              isAskingAgain = true
            }
          }
        }
        ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
      }
    } else if source.stage.isUnderway {
      SummaryBeingMade(text: update?.text ?? "") {
        standing
      }
      .safeAreaInset(edge: .bottom) {
        cancelButton
          .padding(Theme.Distance.inset)
      }
      .navigationTitle("Summary")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) }
      }
    } else if model.downloaded == nil {
      ModelDownloadView(download: model)
        .navigationTitle("Summary")
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Close", action: backOut) }
        }
    } else {
      question
    }
  }

  /// Go back to the Summary there is, or close the sheet without one.
  private func backOut() {
    if isAskingAgain { isAskingAgain = false } else { close() }
  }

  /// Ask whether to summarize the Recording, and what it was.
  private var question: some View {
    Form {
      if !isAskingAgain, case .ended(let failure) = source.stage {
        Section { FailureLabel(failure: failure) }
          .sheetCells()
      }
      Section {
        TextField(
          "What the recording was", text: $description,
          prompt: Text("What was it? (optional)").foregroundStyle(Theme.ink2), axis: .vertical
        )
        .lineLimit(2...6)
        .foregroundStyle(Theme.ink)
      } footer: {
        Text(
          "For example, a budget meeting with Dana and Yoav. It helps to get names and terms "
            + "right."
            + (isAskingAgain ? " The new summary replaces the one you have once it is ready." : "")
        )
        .foregroundStyle(Theme.ink2)
      }
      .sheetCells()
    }
    // Less than the system's, for half a screen to show all there is to say.
    .contentMargins(.top, Theme.Distance.close, for: .scrollContent)
    .sheetBackground()
    .safeAreaInset(edge: .bottom) {
      WideButton(title: isAskingAgain ? "Summarize Again" : "Summarize") {
        source.summarize(description: description)
        isAskingAgain = false
      }
      .padding(Theme.Distance.inset)
      .background(Theme.raised)
    }
    .navigationTitle(isAskingAgain ? "Summarize Again?" : "Summarize Recording?")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("Cancel", action: backOut)
      }
    }
  }

  private var standing: some View {
    TranscriptionStanding(
      standing: update == nil ? .summaryWaiting : source.summarizing,
      symbol: "list.bullet.clipboard", progress: update?.fraction)
  }

  private var cancelButton: some View {
    Button(role: .destructive) {
      source.cancel()
    } label: {
      BarButtonLabel(title: "Cancel Summary", symbol: "xmark", color: Theme.danger)
        .frame(minHeight: Theme.Distance.touchTarget)
    }
    .buttonStyle(.bordered)
    .tint(Theme.danger)
  }

  /// Have VoiceOver say what came of a Summary that was being made.
  private func announce(_ stage: SummaryStage, after previous: SummaryStage) {
    guard previous.isUnderway else { return }
    switch stage {
    case .waiting, .making: break
    case .idle: AccessibilityNotification.Announcement("The summary is ready.").post()
    case .ended(let failure): AccessibilityNotification.Announcement(failure.message).post()
    }
  }

  /// Have VoiceOver say how the download of the model ended.
  private func announce(_ state: ModelDownloadState, after previous: ModelDownloadState) {
    guard previous.isDownloading else { return }
    switch state {
    case .done:
      AccessibilityNotification.Announcement("The summary model is downloaded.").post()
    case .failed(let failure): AccessibilityNotification.Announcement(failure.message).post()
    case .missing, .waitingForWiFi, .downloading: break
    }
  }
}

/// Say why no Summary came about.
private struct FailureLabel: View {
  let failure: SummaryFailure

  var body: some View {
    Label {
      Text(failure.message)
        .foregroundStyle(Theme.ink)
    } icon: {
      Image(systemName: "exclamationmark.triangle")
        .foregroundStyle(Theme.warning)
    }
    .labelStyle(RowLabelStyle())
  }
}

/// Show a Summary while it is written, below how far it is. The page moves along with the
/// text until the person scrolls back.
private struct SummaryBeingMade<Status: View>: View {
  let text: String
  @ViewBuilder let status: Status

  @State private var position = ScrollPosition(edge: .top)
  @State private var place = ReadingPlace(isFollowing: true)

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Distance.parts) {
        status
        SummaryText(elements: Summary.elements(of: text))
      }
      .padding(Theme.Distance.pageMargin)
    }
    .scrollPosition($position)
    .following(text.isEmpty ? nil : text, position: $position, place: $place)
  }
}

/// Show a Summary to read, and the two ways of taking it out of the app.
private struct SummaryPage<Status: View>: View {
  let summary: Summary

  /// What to highlight in it, and to open it at.
  let words: SearchWords?

  /// What there is to say above it, if anything.
  @ViewBuilder let status: Status

  var body: some View {
    let elements = summary.elements
    ScrollViewReader { reader in
      ScrollView {
        VStack(alignment: .leading, spacing: Theme.Distance.parts) {
          status
          SummaryText(elements: elements, words: words)
            .textSelection(.enabled)
        }
        .padding(Theme.Distance.pageMargin)
      }
      .onAppear {
        guard let words,
          let line = elements.firstIndex(where: { !words.ranges(in: $0.text).isEmpty })
        else { return }
        reader.scrollTo(line, anchor: .center)
      }
    }
    .toolbar {
      // One on each side, for the bar to stand in the middle.
      ToolbarSpacer(.flexible, placement: .bottomBar)
      ToolbarItemGroup(placement: .bottomBar) {
        Button {
          UIPasteboard.general.string = summary.plainText
        } label: {
          BarButtonLabel(title: "Copy", symbol: "document.on.document")
        }
        ShareLink(item: summary.plainText) {
          BarButtonLabel(title: "Share", symbol: "square.and.arrow.up")
        }
      }
      ToolbarSpacer(.flexible, placement: .bottomBar)
    }
  }
}

/// Set the lines of a Summary.
private struct SummaryText: View {
  let elements: [Summary.Element]

  /// What to highlight in them, if anything.
  var words: SearchWords?

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Distance.close) {
      ForEach(elements.indices, id: \.self) { index in
        line(elements[index])
          .padding(.top, startsPart(index) ? Theme.Distance.parts : 0)
          .id(index)
      }
    }
    .multilineTextAlignment(.leading)
    .frame(maxWidth: .infinity, alignment: .leading)
    // It is Hebrew, so it starts at the right edge whatever the language of the phone.
    .environment(\.layoutDirection, .rightToLeft)
  }

  @ViewBuilder private func line(_ element: Summary.Element) -> some View {
    switch element {
    case .heading(let text):
      Text(highlighted(text))
        .font(Theme.Style.entryName)
        .foregroundStyle(Theme.ink)
        .accessibilityAddTraits(.isHeader)
    case .item(let text):
      HStack(alignment: .firstTextBaseline, spacing: Theme.Distance.close) {
        Text("•")
          .foregroundStyle(Theme.ink2)
          .accessibilityHidden(true)
        sentence(text)
      }
    case .paragraph(let text): sentence(text)
    }
  }

  private func highlighted(_ text: String) -> AttributedString {
    AttributedString(text, highlighting: words?.ranges(in: text) ?? [])
  }

  private func sentence(_ text: String) -> some View {
    Text(highlighted(text))
      .font(Theme.Style.body)
      .foregroundStyle(Theme.ink)
      .fixedSize(horizontal: false, vertical: true)
  }

  /// Whether the block at `index` begins another part of the Summary than the first.
  private func startsPart(_ index: Int) -> Bool {
    guard index > 0, case .heading = elements[index] else { return false }
    return true
  }
}
