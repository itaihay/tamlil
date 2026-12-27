/// Take the system's audio and give it back.
///
/// This is the seam between the rules in `AudioAccess` and the system, which
/// answers later and not at once. It is asked for one thing at a time.
@MainActor
public protocol AudioSession: AnyObject {
  /// Called when the system takes the audio away, as for a phone call, and not
  /// when Tamlil gave it back.
  var whenLost: (@MainActor () -> Void)? { get set }

  /// Ask for the audio, which silences other apps, and call `answer` with
  /// whether it was granted.
  func activate(_ answer: @escaping @MainActor (Bool) -> Void)

  /// Give the audio back, so that other apps may resume, and call `done` once
  /// that is over, whether or not it went well.
  func deactivate(_ done: @escaping @MainActor () -> Void)
}

/// Hold the system's audio for as long as Tamlil needs it, and ask for it only
/// when Tamlil does not have it.
///
/// The person may do anything while the system has yet to answer. So this keeps
/// what is wanted apart from what the system has granted, and compares the two
/// with each answer.
@MainActor
final class AudioAccess {
  enum News {
    /// There can be sound now.
    case granted

    /// The system refused the audio, and it is still wanted.
    case refused

    /// The system took the audio away.
    case lost
  }

  private enum Wish: Equatable {
    /// Something is to be heard. Each time this is wanted anew it has another
    /// number, which tells whom a refusal is for.
    case sound(Int)

    /// Nothing is to be heard for now. The audio is kept, but not asked for.
    case quiet

    /// The audio is to be given back.
    case none
  }

  private enum State {
    case without

    /// Asked for on behalf of the wish with this number. If the audio was lost
    /// meanwhile, a grant may be from before that.
    case asking(Int, wasLost: Bool)

    case held
    case givingBack
  }

  /// Called with what becomes of the audio.
  var tell: ((News) -> Void)?

  private var wish = Wish.none
  private var state = State.without
  private var wishes = 0

  private let session: any AudioSession

  init(session: any AudioSession) {
    self.session = session
    session.whenLost = { [weak self] in self?.lose() }
  }

  /// Want sound, and tell `granted` once there can be: at once if the audio is
  /// held.
  func request() {
    if case .sound = wish {
      // Still the same wish, as when only the speed was changed.
    } else {
      wishes += 1
      wish = .sound(wishes)
    }
    if case .held = state { tell?(.granted) } else { proceed() }
  }

  /// Want silence for now, and keep the audio.
  func rest() {
    if case .sound = wish { wish = .quiet }
  }

  /// Give the audio back, or do so once it is granted.
  func giveBack() {
    wish = .none
    proceed()
  }

  /// Do what the wish needs, unless the system has yet to answer.
  private func proceed() {
    switch (state, wish) {
    case (.without, .sound(let number)):
      state = .asking(number, wasLost: false)
      session.activate { [weak self] in self?.take(answer: $0) }
    case (.held, .none): deactivate()
    default: break
    }
  }

  private func deactivate() {
    state = .givingBack
    session.deactivate { [weak self] in
      self?.state = .without
      self?.proceed()
    }
  }

  private func take(answer isGranted: Bool) {
    guard case .asking(let number, let wasLost) = state else { return }
    guard isGranted else {
      state = .without
      if wish == .sound(number) {
        wish = .quiet
        tell?(.refused)
      } else {
        // The refusal is not for what is wanted now, which is asked for anew.
        proceed()
      }
      return
    }
    // Whether it is still held is not known, so begin again from without.
    guard !wasLost else { return deactivate() }
    state = .held
    if case .sound = wish { tell?(.granted) } else { proceed() }
  }

  private func lose() {
    switch state {
    case .held: state = .without
    case .asking(let number, _): state = .asking(number, wasLost: true)
    case .without, .givingBack: break
    }
    rest()
    tell?(.lost)
  }
}
