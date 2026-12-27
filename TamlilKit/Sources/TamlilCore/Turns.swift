import Foundation

/// A store of Recordings, some of which may be waiting to be transcribed.
@MainActor
protocol TurnTaker: AnyObject {
  /// The turns of all that are waiting.
  var turns: [Int] { get }

  /// Those that are waiting without being in the Line: at launch all of them, and later the
  /// ones that no speech model could be loaded for.
  var outsideLine: [(id: UUID, turn: Int)] { get }

  /// Ask the Line to transcribe the Recording `id`.
  func joinLine(with id: UUID, _ position: LinePosition)
}

/// Number the turns of the Recordings that are waiting, in one order for the Entries and the
/// Unsaved Recordings.
///
/// The Line knows the order while the app runs, and these numbers are what is left of it
/// afterwards. They follow what is asked of the Line: the lowest for the next place in it, the
/// highest for its end. They mean the same in every store, so a Recording can take its own
/// along from one to another.
@MainActor
final class Turns {
  /// It must not keep a store alive, which holds on to this.
  private struct Member { weak var store: (any TurnTaker)? }

  private var members: [Member] = []

  private var stores: [any TurnTaker] { members.compactMap(\.store) }

  /// The turn of one that goes to the end of the Line.
  var last: Int { (stores.flatMap(\.turns).max() ?? 0) + 1 }

  /// The turn of one that goes ahead of all that are waiting.
  var next: Int { (stores.flatMap(\.turns).min() ?? 0) - 1 }

  /// How many Recordings whose turn is before `turn` are waiting without being in the Line.
  func outsideLineCount(before turn: Int = .max) -> Int {
    stores.reduce(0) { count, store in count + store.outsideLine.count { $0.turn < turn } }
  }

  /// Count the Recordings of `store` in from now on.
  func include(_ store: any TurnTaker) { members.append(Member(store: store)) }

  /// Put every waiting Recording that is not in the Line at its end, by turn, whichever store
  /// has it.
  func joinLine() {
    let left = stores.flatMap { store in store.outsideLine.map { (store: store, waiting: $0) } }
      .sorted { $0.waiting.turn < $1.waiting.turn }
    for (store, waiting) in left { store.joinLine(with: waiting.id, .atEnd) }
  }
}
