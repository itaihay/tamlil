import SwiftUI
import TamlilCore
import TamlilEngine
import UIKit

/// Show the Summary of a finished Transcript. Without one, or to make it again, ask first, and
/// then show only how far it is until all of it is there. While there is no model to write it,
/// offer to download that, and show how the download is getting on.
///
/// Closing the sheet leaves a Summary that is being made, or a download, to go on.
struct SummarySheet: View {
  /// The Recording whose Summary it is.
  let source: OpenRecording

  /// The words to highlight in the Summary, if a search found them there.
  var words: SearchWords?

  /// What the person writes of the Recording, for a Summary that is yet to be made. It is kept by
  /// the page, for it to be there again once they have named the Speakers.
  @Binding var description: String

  /// What closes the sheet and has the Speakers named, or `nil` if none that is shown goes by a
  /// number.
  let nameSpeakers: (() -> Void)?

  /// Called when the person is done, or backs out.
  let close: () -> Void

  /// Whether the person is asked about making the Summary again.
  @State private var isAskingAgain = false

  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(SummaryModels.self) private var models

  var body: some View {
    NavigationStack {
      content
        .background(Theme.raised)
        .noticesAtTop(isOnRaised: true)
        .navigationBarTitleDisplayMode(.inline)
    }
    .presentationDetents(needsAllOfIt ? [.large] : [.medium, .large])
    .onChange(of: stage) { old, new in announce(new, after: old) }
    .onChange(of: models.chosen.state) { old, new in announce(new, after: old) }
  }

  private var stage: SummaryStage { source.recording.summaryStage }

  /// Whether half a screen has no room for what there is to show.
  private var needsAllOfIt: Bool {
    source.recording.hasSummary || typeSize.isAccessibilitySize
  }

  /// How far the Summary is that is being made, if one is.
  private var update: SummaryUpdate? {
    if case .making(let update) = stage { update } else { nil }
  }

  @ViewBuilder private var content: some View {
    if source.recording.hasSummary, !isAskingAgain,
      let summary = source.keeper.summary(of: source.id)
    {
      SummaryPage(summary: summary, words: words) {
        // The old one can be read until the new one takes its place.
        if stage.isUnderway {
          standing
          cancelButton
          Divider().overlay(Theme.line)
        } else if case .ended(let failure) = stage {
          FailureLabel(failure: failure)
          Divider().overlay(Theme.line)
        }
      }
      .navigationTitle("Summary")
      .toolbar {
        if !stage.isUnderway {
          ToolbarItem(placement: .topBarLeading) {
            Button("Summarize Again", systemImage: "arrow.clockwise") {
              // Unless they wrote another before they went to name the Speakers.
              if description.isEmpty { description = summary.description ?? "" }
              isAskingAgain = true
            }
          }
        }
        ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
      }
    } else if stage.isUnderway {
      ScrollView {
        standing
          .padding(Theme.Distance.pageMargin)
      }
      .safeAreaInset(edge: .bottom) {
        cancelButton
          .padding(Theme.Distance.inset)
      }
      .navigationTitle("Summary")
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) }
      }
    } else if models.current == nil {
      ModelDownloadView(models: models)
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
    if isAskingAgain {
      isAskingAgain = false
      description = ""
    } else {
      close()
    }
  }

  /// Ask whether to summarize the Recording, and what it was, and offer to name its Speakers first.
  private var question: some View {
    Form {
      if !isAskingAgain, case .ended(let failure) = stage {
        Section { FailureLabel(failure: failure) }
          .sheetCells()
      }
      if let nameSpeakers {
        Section {
          Button("Name Speakers…", systemImage: "person.2", action: nameSpeakers)
        } footer: {
          Text("Some speakers have only a number. Name them first for the summary to use names.")
            .foregroundStyle(Theme.ink2)
        }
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
        source.keeper.summarize(source.id, description: description)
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
      standing: update == nil ? .summaryWaiting : .summarizing,
      symbol: "list.bullet.clipboard", progress: update?.fraction)
  }

  private var cancelButton: some View {
    Button(role: .destructive) {
      source.keeper.cancelSummary(source.id)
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

/// Show a Summary to read, and the two ways of taking it out of the app.
private struct SummaryPage<Status: View>: View {
  let summary: Summary

  /// What to highlight in it, and to open it at.
  let words: SearchWords?

  /// What there is to say above it, if anything.
  @ViewBuilder let status: Status

  /// What all of it goes by, for scrolling to its top. Its lines go by their index.
  private static var page: String { "page" }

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
        .id(Self.page)
      }
      // Another one took its place, which is to be read from its beginning.
      .onChange(of: summary) { reader.scrollTo(Self.page, anchor: .top) }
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
