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
  private var hasStarted = false

  /// Create a loader that obtains its model from `makeModel`.
  public init(_ makeModel: @escaping @Sendable () throws -> Model) {
    self.makeModel = makeModel
  }

  /// Obtain the model away from the main actor, so the screen stays
  /// responsive while tens of megabytes of weights are read.
  ///
  /// Only the first call does anything: a screen may ask again each time it
  /// appears, and a second copy of the weights must not be the price.
  public func load() async {
    guard !hasStarted else { return }
    hasStarted = true

    let makeModel = makeModel
    do {
      model = try await Task.detached(priority: .userInitiated) { try makeModel() }.value
      status = .loaded
    } catch {
      status = .failed
    }
  }
}
