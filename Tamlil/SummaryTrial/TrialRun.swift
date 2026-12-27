import Foundation
import TamlilCore
import TamlilEngine
import os

/// Keep what came of trying one model on one Transcript.
struct TrialRun: Codable, Identifiable {
  enum Outcome: Codable {
    /// Still so when the app starts, it was closed in the middle, most likely by iOS for
    /// want of memory.
    case running
    case finished
    case cancelled
    case failed
  }

  var id = UUID()
  var date = Date.now
  let model: TrialModel

  /// The name of the Entry. It is private, and so is `summary`: `row` has neither.
  let recording: String

  let words: Int

  /// How long the Recording is, in seconds.
  let length: TimeInterval?

  let hasDescription: Bool
  let context: Int
  let mapsFile: Bool

  var outcome = Outcome.running
  var seconds = 0.0
  var memory = MemoryPeak()
  var tally = LlamaWriter.Tally()
  var isPhoneHot = false
  var summary = ""

  /// What to say of how it ended.
  var outcomeText: String {
    switch outcome {
    case .running: "Tamlil was closed before it finished"
    case .finished: tally.cutOff > 0 ? "Finished, cut off \(tally.cutOff) times" : "Finished"
    case .cancelled: "Cancelled"
    case .failed:
      switch tally.problem {
      case .notLoaded: "The model couldn't be loaded"
      case .noContext: "No memory for the text"
      case .notDecoded(let code): "llama.cpp gave up (\(code))"
      case .tooLong: "The text was too long"
      case nil: "Failed"
      }
    }
  }

  /// The heads of the columns of `row`, as a table in Markdown.
  static let tableHead = """
    | Model | Recording | Words | Description | Reads at once | File | Texts | Seconds | Loading | Read | Written | Peak memory | With the file | Least left | Hot | Outcome |
    |---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
    """

  /// All that was measured, as a row of a table in Markdown.
  var row: String {
    let cells = [
      model.rawValue, length.map { "\(Int(($0 / 60).rounded())) min" } ?? "", "\(words)",
      hasDescription ? "yes" : "no", "\(context)", mapsFile ? "mapped" : "copied",
      "\(tally.texts)", seconds.formatted(.number.precision(.fractionLength(0))),
      tally.secondsLoading.formatted(.number.precision(.fractionLength(1))),
      speed(tally.tokensRead, in: tally.secondsReading),
      speed(tally.tokensWritten, in: tally.secondsWriting), gigabytes(memory.footprint),
      gigabytes(memory.resident), memory.leastLeft.map(gigabytes) ?? "",
      isPhoneHot ? "yes" : "no", outcomeText,
    ]
    return "| " + cells.joined(separator: " | ") + " |"
  }

  private func speed(_ tokens: Int, in seconds: Double) -> String {
    guard seconds > 0 else { return "\(tokens)" }
    return "\(tokens), \(Int((Double(tokens) / seconds).rounded())) per s"
  }
}

/// Write `bytes` in gigabytes of a billion, as the comparison does.
func gigabytes(_ bytes: UInt64) -> String { String(format: "%.2f GB", Double(bytes) / 1e9) }

/// The most memory the app has taken while it was looked at.
struct MemoryPeak: Codable {
  /// What iOS counts against the app's limit.
  var footprint: UInt64 = 0

  /// All that is in memory, with what is only mapped from a file.
  var resident: UInt64 = 0

  /// How much more the app could have taken when it was closest to the limit.
  var leastLeft: UInt64?

  /// Look at how much is taken now.
  mutating func look() {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { info in
      info.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(Self.thisTask, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    if result == KERN_SUCCESS {
      footprint = max(footprint, info.phys_footprint)
      resident = max(resident, info.resident_size)
    }
    let left = UInt64(os_proc_available_memory())
    // The simulator has no limit, and says 0.
    if left > 0 { leastLeft = min(leastLeft ?? left, left) }
  }

  /// Not `mach_task_self_`, which is a variable that Swift finds unsafe to share.
  private static let thisTask = task_self_trap()
}
