import SwiftUI
import TamlilCore
import TamlilEngine
import UIKit

/// Show the Summary of a finished Entry. Without one, ask whether to make it, and then show
/// how far it is.
///
/// Closing the sheet leaves a Summary that is being made to go on.
struct SummarySheet: View {
  let library: Library<SpeechModel>
  let entry: Entry

  /// Called when the person is done, or backs out.
  let close: () -> Void

  /// What the person writes of the Recording, for a Summary that is yet to be made.
  @State private var description = ""

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    NavigationStack {
      content
        .background(Theme.raised)
        .noticesAtTop(isOnRaised: true)
        .navigationBarTitleDisplayMode(.inline)
    }
    .presentationDetents(needsAllOfIt ? [.large] : [.medium, .large])
    .onChange(of: entry.summaryStage) { old, new in announce(new, after: old) }
  }

  /// Whether half a screen has no room for what there is to show.
  private var needsAllOfIt: Bool { entry.hasSummary || typeSize.isAccessibilitySize }

  @ViewBuilder private var content: some View {
    if case .making(let fraction) = entry.summaryStage {
      progress(fraction)
    } else if entry.hasSummary, let summary = library.summary(of: entry.id) {
      SummaryPage(summary: summary)
        .navigationTitle("Summary")
        .toolbar {
          ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
        }
    } else {
      question
    }
  }

  /// Ask whether to summarize the Recording, and what it was.
  private var question: some View {
    Form {
      if case .ended(let failure) = entry.summaryStage {
        Section {
          Label {
            Text(failure.message)
              .foregroundStyle(Theme.ink)
          } icon: {
            Image(systemName: "exclamationmark.triangle")
              .foregroundStyle(Theme.warning)
          }
          .labelStyle(RowLabelStyle())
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
        )
        .foregroundStyle(Theme.ink2)
      }
      .sheetCells()
    }
    // Less than the system's, for half a screen to show all there is to say.
    .contentMargins(.top, Theme.Distance.close, for: .scrollContent)
    .sheetBackground()
    .safeAreaInset(edge: .bottom) {
      WideButton(title: "Summarize") {
        library.summarize(entry.id, description: description)
      }
      .padding(Theme.Distance.inset)
      .background(Theme.raised)
    }
    .navigationTitle("Summarize Recording?")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
    }
  }

  private func progress(_ fraction: Double) -> some View {
    ScrollView {
      TranscriptionStanding(
        standing: .summarizing, symbol: "list.bullet.clipboard", progress: fraction
      )
      .padding(Theme.Distance.pageMargin)
    }
    .safeAreaInset(edge: .bottom) {
      Button(role: .destructive) {
        library.cancelSummary(entry.id)
      } label: {
        BarButtonLabel(title: "Cancel Summary", symbol: "xmark", color: Theme.danger)
          .frame(minHeight: Theme.Distance.touchTarget)
      }
      .buttonStyle(.bordered)
      .tint(Theme.danger)
      .padding(Theme.Distance.inset)
    }
    .navigationTitle("Summary")
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) }
    }
  }

  /// Have VoiceOver say what came of a Summary that was being made.
  private func announce(_ stage: SummaryStage, after previous: SummaryStage) {
    guard case .making = previous else { return }
    switch stage {
    case .making: break
    case .idle: AccessibilityNotification.Announcement("The summary is ready.").post()
    case .ended(let failure): AccessibilityNotification.Announcement(failure.message).post()
    }
  }
}

/// Show a Summary to read, and the two ways of taking it out of the app.
private struct SummaryPage: View {
  let summary: Summary

  var body: some View {
    let blocks = summary.blocks

    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Distance.close) {
        ForEach(blocks.indices, id: \.self) { index in
          line(blocks[index])
            .padding(.top, startsPart(index, of: blocks) ? Theme.Distance.parts : 0)
        }
      }
      .multilineTextAlignment(.leading)
      .textSelection(.enabled)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(Theme.Distance.pageMargin)
      // It is Hebrew, so it starts at the right edge whatever the language of the phone.
      .environment(\.layoutDirection, .rightToLeft)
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

  @ViewBuilder private func line(_ block: Summary.Block) -> some View {
    switch block {
    case .heading(let text):
      Text(text)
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

  private func sentence(_ text: String) -> some View {
    Text(text)
      .font(Theme.Style.body)
      .foregroundStyle(Theme.ink)
      .fixedSize(horizontal: false, vertical: true)
  }

  /// Whether the block at `index` begins another part of the Summary than the first.
  private func startsPart(_ index: Int, of blocks: [Summary.Block]) -> Bool {
    guard index > 0, case .heading = blocks[index] else { return false }
    return true
  }
}
