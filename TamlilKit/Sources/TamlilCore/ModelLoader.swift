import Observation

/// Where the speech model stands, as the app's screen presents it.
public enum ModelStatus: Equatable, Sendable {
  case loading
  case loaded
  case failed

  /// The sentence shown to the person for this status.
  public var message: String {
    switch self {
    case .loading: "Loading the speech model…"
    case .loaded: "The speech model loaded."
    case .failed: "The speech model couldn't be loaded."
    }
  }

  /// The same in a word or two, for where it is clear that the model is meant.
  public var label: String {
    switch self {
    case .loading: "Loading…"
    case .loaded: "Loaded"
    case .failed: "Couldn't be loaded"
    }
  }

  /// The sentence that tells the person why nothing starts, or `nil` once there is
  /// nothing in the way.
  public var notice: String? { self == .loaded ? nil : message }
}

/// Own the app's one speech model and the status of obtaining it.
///
/// The loader is generic over the model so that the core target can drive
/// the loading without depending on the engine that supplies the model.
@MainActor
@Observable
public final class ModelLoader<Model: Sendable> {
  public private(set) var status: ModelStatus = .loading

  /// The model, once `load()` has succeeded.
  public private(set) var model: Model?

  private let makeModel: @Sendable () throws -> Model

  /// The one attempt to obtain the model, kept so that everybody who asks
  /// waits for that attempt rather than starting another.
  private var attempt: Task<Void, Never>?

  /// Create a loader that obtains its model from `makeModel`.
  public init(_ makeModel: @escaping @Sendable () throws -> Model) {
    self.makeModel = makeModel
  }

  /// Obtain the model, and return once it is either in hand or known to be
  /// unobtainable.
  ///
  /// Only the first call makes a model: a screen may ask again each time it
  /// appears, and a second copy of the weights must not be the price. Every
  /// other call waits for that one attempt, so a caller that needs the model
  /// and not merely a status to show never has to ask twice.
  public func load() async {
    await (attempt ?? startLoading()).value
  }

  /// Begin the one attempt to obtain the model, making it away from the main
  /// actor so that the screen stays responsive while tens of megabytes of
  /// weights are read.
  ///
  /// The attempt is recorded before it can suspend, which is what keeps two
  /// callers arriving at once from starting one each.
  private func startLoading() -> Task<Void, Never> {
    let makeModel = makeModel
    let attempt = Task { @MainActor in
      do {
        model = try await Task.detached(priority: .userInitiated) { try makeModel() }.value
        status = .loaded
      } catch {
        status = .failed
      }
    }
    self.attempt = attempt
    return attempt
  }
}
