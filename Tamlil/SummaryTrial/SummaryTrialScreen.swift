import SwiftUI
import TamlilCore
import TamlilEngine
import UIKit

/// Download the summary models, try them on Transcripts of the Library, and read what came
/// of it (#92).
struct SummaryTrialScreen: View {
  let library: Library<SpeechModel>

  private let trial = SummaryTrial.shared
  private let downloads = TrialDownloads.shared

  @State private var model = TrialModel.e4b
  @State private var chosen: Entry.ID?
  @State private var description = ""
  @State private var settings = LlamaWriter.Settings()
  @State private var isUnreadable = false

  @Environment(\.dismiss) private var dismiss

  private var entries: [Entry] { library.entries.filter(\.canBeSummarized) }

  var body: some View {
    NavigationStack {
      Form {
        models
        if trial.update == nil { question } else { underway }
        results
      }
      .sheetBackground()
      .navigationTitle("Try Summary Models")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
      }
      .alert("The saved transcript couldn't be read", isPresented: $isUnreadable) {}
    }
    .onAppear { chosen = chosen ?? entries.first?.id }
  }

  private var models: some View {
    Section {
      ForEach(TrialModel.allCases) { model in
        HStack {
          VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
            Text(model.rawValue)
              .foregroundStyle(Theme.ink)
            Text(standing(of: model))
              .font(Theme.Style.small)
              .foregroundStyle(Theme.ink2)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          switch downloads.stages[model] ?? .missing {
          case .missing: Button("Download") { downloads.fetch(model) }
          case .failed: Button("Try Again") { downloads.fetch(model) }
          case .downloading(let fraction): ProgressView(value: fraction).frame(width: 80)
          case .checking: ProgressView()
          case .ready:
            Button("Delete", role: .destructive) { downloads.delete(model) }
              .disabled(trial.update != nil)
          }
        }
        .buttonStyle(.borderless)
      }
    } header: {
      Text("Models").foregroundStyle(Theme.ink2)
    } footer: {
      Text("Downloads need Wi-Fi. Keep Tamlil open until they are done.")
        .foregroundStyle(Theme.ink2)
    }
    .sheetCells()
  }

  private func standing(of model: TrialModel) -> String {
    switch downloads.stages[model] ?? .missing {
    case .missing: model.size
    case .downloading(let fraction): "\(Int(fraction * 100))% of \(model.size)"
    case .checking: "Checking the file"
    case .ready: "On this phone, \(model.size)"
    case .failed(let reason): reason
    }
  }

  private var question: some View {
    Section {
      Picker("Model", selection: $model) {
        ForEach(TrialModel.allCases) { Text($0.rawValue).tag($0) }
      }
      Picker("Recording", selection: $chosen) {
        if entries.isEmpty { Text("None").tag(Entry.ID?.none) }
        ForEach(entries) { entry in
          Text(title(of: entry)).tag(Entry.ID?.some(entry.id))
        }
      }
      TextField("What was it? (optional)", text: $description, axis: .vertical)
        .lineLimit(1...4)
      Picker("Reads at once", selection: $settings.context) {
        Text("8,192 tokens").tag(8192)
        Text("6,144 tokens").tag(6144)
      }
      Toggle("Use the file from disk", isOn: $settings.mapsFile)
      Button("Summarize", action: start)
        .disabled(downloads.stages[model] != .ready || chosen == nil)
    } header: {
      Text("Try").foregroundStyle(Theme.ink2)
    } footer: {
      Text("Keep Tamlil open meanwhile. Your Library isn't changed.")
        .foregroundStyle(Theme.ink2)
    }
    .sheetCells()
  }

  private func title(of entry: Entry) -> String {
    guard let length = entry.length else { return entry.name }
    return "\(entry.name) (\(max(1, Int((length / 60).rounded()))) min)"
  }

  private func start() {
    guard let entry = entries.first(where: { $0.id == chosen }) else { return }
    guard let transcript = library.transcript(of: entry.id) else {
      isUnreadable = true
      return
    }
    trial.start(model, on: transcript, of: entry, description: description, settings: settings)
  }

  private var underway: some View {
    Section {
      ProgressView(value: trial.update?.fraction ?? 0) {
        Text("Summarizing \(Int((trial.update?.fraction ?? 0) * 100))%")
      }
      if let text = trial.update?.text, !text.isEmpty {
        SummaryText(elements: Summary.elements(of: text))
      }
      Button("Cancel", role: .destructive) { trial.cancel() }
    } header: {
      Text("Try").foregroundStyle(Theme.ink2)
    }
    .sheetCells()
  }

  /// What was tried, without the one that is being made.
  private var finished: [TrialRun] { trial.update == nil ? trial.runs : Array(trial.runs.dropFirst()) }

  @ViewBuilder private var results: some View {
    if !finished.isEmpty {
      Section {
        ForEach(finished) { run in
          NavigationLink {
            TrialRunPage(run: run)
          } label: {
            VStack(alignment: .leading, spacing: Theme.Distance.rowLines) {
              Text("\(run.model.rawValue), \(run.recording)")
                .foregroundStyle(Theme.ink)
              Text(
                "\(Int(run.seconds.rounded())) s, \(gigabytes(run.memory.footprint)) at most. "
                  + run.outcomeText
              )
              .font(Theme.Style.small)
              .foregroundStyle(run.outcome == .finished ? Theme.ink2 : Theme.warning)
            }
          }
        }
        .onDelete { if trial.update == nil { trial.delete(at: $0) } }
        .deleteDisabled(trial.update != nil)
        Button("Copy Measurements") { UIPasteboard.general.string = trial.table }
      } header: {
        Text("Results").foregroundStyle(Theme.ink2)
      } footer: {
        Text("The copy has no names and no text from your recordings.")
          .foregroundStyle(Theme.ink2)
      }
      .sheetCells()
    }
  }
}

/// Show one Summary that was tried, with all that was measured.
private struct TrialRunPage: View {
  let run: TrialRun

  var body: some View {
    Form {
      Section {
        LabeledContent("Outcome", value: run.outcomeText)
        LabeledContent("Seconds", value: "\(Int(run.seconds.rounded()))")
        LabeledContent("Peak memory", value: gigabytes(run.memory.footprint))
        LabeledContent("With the model's file", value: gigabytes(run.memory.resident))
        if let left = run.memory.leastLeft {
          LabeledContent("Least memory left", value: gigabytes(left))
        }
        LabeledContent("Read in", value: run.tally.texts > 1 ? "\(run.tally.texts - 1) parts" : "One go")
      }
      .sheetCells()
      if !run.summary.isEmpty {
        Section {
          SummaryText(elements: Summary.elements(of: run.summary))
            .textSelection(.enabled)
          Button("Copy Summary") { UIPasteboard.general.string = run.summary }
        }
        .sheetCells()
      }
    }
    .sheetBackground()
    .navigationTitle(run.model.rawValue)
    .navigationBarTitleDisplayMode(.inline)
  }
}
