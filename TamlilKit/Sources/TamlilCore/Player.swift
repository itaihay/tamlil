import Foundation
import Observation

/// Name a Recording that can be played, by where Tamlil holds it.
public enum PlayableRecording: Hashable, Sendable {
  /// The Recording of this Entry of the Library.
  case entry(Entry.ID)

  /// This Unsaved Recording.
  case unsaved(UnsavedRecording.ID)
}

/// How fast a Recording is played.
///
/// The raw values are what is saved, so a case may be added but never changed.
public enum PlaybackSpeed: Double, CaseIterable, Sendable {
  case threeQuarters = 0.75
  case normal = 1
  case oneAndAQuarter = 1.25
  case oneAndAHalf = 1.5
  case double = 2

  /// The speed as the person sees it, such as "1.25×".
  public var label: String { number + "×" }

  /// The speed as VoiceOver reads it out, such as "1.25 times".
  public var spokenLabel: String { self == .normal ? "Normal" : number + " times" }

  private var number: String {
    switch self {
    case .threeQuarters: "0.75"
    case .normal: "1"
    case .oneAndAQuarter: "1.25"
    case .oneAndAHalf: "1.5"
    case .double: "2"
    }
  }
}

/// What the audio tells of the file that is open. Times are seconds from the
/// start of the Recording.
public enum AudioReport: Equatable, Sendable {
  /// The Recording is this long, which is known once enough of it has been read.
  case length(TimeInterval)

  /// Playing has got this far.
  case time(TimeInterval)

  /// Playing reached the end and stopped there.
  case ended

  /// Something outside Tamlil stopped the audio or ought to, such as headphones
  /// being unplugged.
  case interrupted

  /// The file cannot be played.
  case failed
}

/// Make the sound of one file at a time.
///
/// This is the seam between the rules in `Player` and the system's audio, and
/// what lets those rules be tested without any.
@MainActor
public protocol AudioOutput: AnyObject {
  /// Open `file` at `time`, silent until it is told to play, in place of any
  /// that is open. If there is an `end` it stops there, as it otherwise does at
  /// the end of the file.
  ///
  /// It returns at once, and `report` is called with what there is to tell for
  /// as long as this file is the one that is open.
  func open(
    _ file: URL, at time: TimeInterval, until end: TimeInterval?,
    report: @escaping @MainActor (AudioReport) -> Void)

  /// Play the open file at this many times its normal speed, or change the speed
  /// if it is playing. The system's audio has been granted by then.
  func play(at speed: Double)

  func pause()

  /// Move to `time` in the open file, whether or not it is playing. No time from
  /// before the move is reported after it.
  func move(to time: TimeInterval)

  /// Let go of the open file, if there is one.
  func close()

  /// Find out how long the Recording in `file` is without opening it, or return
  /// `nil` if that cannot be told.
  func length(of file: URL) async -> TimeInterval?
}

/// Play the Recordings that Tamlil holds, one at a time.
///
/// There is one for the whole app, so that a Recording goes on playing whichever
/// screen the person goes to. It decides what is heard: which Recording, whether
/// it is paused, from which place and how fast. A screen shows what this says of
/// its own Recording, which need not be the one that is heard.
///
/// It also plays Voice Samples, one at a time and in place of a Recording, which is
/// paused and stays so. What a screen shows of a Recording does not change by it.
///
/// The places are kept until the app is closed. The speed is a setting, and stays.
///
/// Playing never begins without the person asking for it: whatever paused a
/// Recording, it stays paused.
@MainActor
@Observable
public final class Player {
  /// The Recording that is playing or paused, or `nil` when there is none, as
  /// before the first is played and after the last was stopped.
  public private(set) var current: PlayableRecording?

  /// Whether `current` is playing rather than paused. It is from the moment the
  /// person asks for it, though the sound waits until the system grants the audio.
  public private(set) var isPlaying = false

  /// The Voice Sample that is playing, and the Recording it is of. It is none of what
  /// is said of `current`, and is over once it was heard to its end.
  private var voiceSample: (sample: VoiceSample, recording: PlayableRecording)?

  /// How fast every Recording is played, from the moment this is set. Voice Samples
  /// are always played at normal speed.
  public var speed: PlaybackSpeed {
    didSet {
      settings.set(speed.rawValue, forKey: Self.speedKey)
      if isPlaying { access.request() }
    }
  }

  /// How far each Recording has been played, for those that were or whose place
  /// the person has chosen.
  private var places: [PlayableRecording: TimeInterval] = [:]

  private var lengths: [PlayableRecording: TimeInterval] = [:]

  /// The Recordings that could not be played when last tried.
  private var failures: Set<PlayableRecording> = []

  /// Where the audio of `current` is.
  @ObservationIgnored private var file: URL?

  /// The Recording whose file is open for a Voice Sample, also once that is over, or
  /// `nil` if the open file is that of `current`.
  @ObservationIgnored private var sampled: PlayableRecording?

  /// Which opening of a file the audio reports about, or `nil` while none is
  /// open. What it still has to say of an earlier one is not listened to.
  @ObservationIgnored private var opening: Int?
  @ObservationIgnored private var openings = 0

  @ObservationIgnored private let audio: any AudioOutput
  @ObservationIgnored private let access: AudioAccess
  @ObservationIgnored private let settings: UserDefaults

  private static let speedKey = "playbackSpeed"

  /// Make a player that is heard through `audio` once `session` grants it, and
  /// keeps the speed in `settings`.
  public init(
    audio: any AudioOutput, session: any AudioSession, settings: UserDefaults = .standard
  ) {
    self.audio = audio
    access = AudioAccess(session: session)
    self.settings = settings
    let saved = settings.object(forKey: Self.speedKey) as? Double
    speed = saved.flatMap(PlaybackSpeed.init) ?? .normal
    access.tell = { [weak self] in self?.take($0) }
  }

  // MARK: - What a screen shows of its Recording

  public func isPlaying(_ recording: PlayableRecording) -> Bool {
    isPlaying && current == recording
  }

  /// Whether this `sample` of `recording` is playing.
  public func isPlaying(_ sample: VoiceSample, of recording: PlayableRecording) -> Bool {
    voiceSample.map { $0.sample == sample && $0.recording == recording } ?? false
  }

  /// Return where in `recording` playing goes on, in seconds from its start.
  public func place(in recording: PlayableRecording) -> TimeInterval { places[recording] ?? 0 }

  /// Return which of `lines`, the ones a screen shows of `recording`, is heard,
  /// or `nil` before the first of them and while `recording` is neither playing nor
  /// paused. A paused one keeps its line, since that is where it goes on.
  public func index(heardIn lines: [some Timed], of recording: PlayableRecording) -> Int? {
    recording == current ? lines.index(heardAt: place(in: recording)) : nil
  }

  /// Return how long `recording` is, or `nil` until that is known.
  public func length(of recording: PlayableRecording) -> TimeInterval? { lengths[recording] }

  /// Whether `recording` could not be played when the person last tried.
  public func hasFailed(_ recording: PlayableRecording) -> Bool { failures.contains(recording) }

  /// Find out how long `recording` is from its `file`, to be shown before it is
  /// played. What is heard does not change.
  public func learnLength(of recording: PlayableRecording, in file: URL) async {
    guard lengths[recording] == nil, let length = await audio.length(of: file) else { return }
    // It may have been played meanwhile, which tells the length too.
    if lengths[recording] == nil { note(length, asLengthOf: recording) }
  }

  // MARK: - What the person asks for

  /// Play `recording`, whose audio is in `file`, from its place, or from the
  /// beginning if that is its end. Any other that is playing keeps its place, and a
  /// Voice Sample stops.
  public func play(_ recording: PlayableRecording, in file: URL) {
    if recording != current || sampled != nil {
      closeFile()
      current = recording
    }
    self.file = file
    failures.remove(recording)
    if isAtEnd(recording) { move(to: 0, in: recording) }
    // First, because the audio may fail while it is being started.
    isPlaying = true
    if opening == nil { open(file, at: place(in: recording)) }
    if isPlaying { access.request() }
  }

  /// Play `recording`, whose audio is in `file`, from `time`, whatever its place was.
  public func play(_ recording: PlayableRecording, in file: URL, from time: TimeInterval) {
    move(to: time, in: recording)
    play(recording, in: file)
  }

  /// Play the Recording that is paused, wherever the person is in the app.
  public func resume() {
    guard let current, let file else { return }
    play(current, in: file)
  }

  /// Play `sample` of `recording`, whose audio is in `file`, from its beginning. A
  /// Recording that is playing is paused, and keeps its place.
  public func play(_ sample: VoiceSample, of recording: PlayableRecording, in file: URL) {
    isPlaying = false
    access.rest()
    failures.remove(recording)
    sampled = recording
    // First, because the audio may fail while it is being started.
    voiceSample = (sample, recording)
    // In place of the file that is open, which may be the same one, and then is not
    // read again.
    open(file, at: sample.start, until: sample.end)
    if voiceSample != nil { access.request() }
  }

  /// Stop the Voice Sample that is playing, if any, because the person asked for it or
  /// left where it is shown. A Recording that it paused stays paused.
  public func stopVoiceSample() {
    guard sampled != nil else { return }
    // A paused Recording keeps the system's audio, as it does without this.
    if current == nil { closeAudio() } else { closeFile() }
  }

  /// Pause what is playing, for the person or because they leave the app. A Voice
  /// Sample is stopped.
  public func pause() {
    guard isPlaying || voiceSample != nil else { return }
    isPlaying = false
    voiceSample = nil
    access.rest()
    audio.pause()
  }

  /// Stop what is playing or paused, so that nothing is. It keeps its place.
  public func stop() {
    guard current != nil else { return }
    closeAudio()
    current = nil
    file = nil
  }

  /// Go to `time` in `recording`, or as near as it gets. If it is playing it goes
  /// on from there, and stops if that is its end. Of one that is not heard, only
  /// the place changes.
  public func move(to time: TimeInterval, in recording: PlayableRecording) {
    let place = clamped(time, in: recording)
    places[recording] = place
    guard recording == current, opening != nil, sampled == nil else { return }
    audio.move(to: place)
    if isAtEnd(recording) { pause() }
  }

  /// Go on by `seconds` in `recording`, or back if that is negative.
  public func skip(by seconds: TimeInterval, in recording: PlayableRecording) {
    move(to: place(in: recording) + seconds, in: recording)
  }

  // MARK: - What becomes of a Recording

  /// Let go of the file of `recording`, which is about to be deleted. If it is
  /// playing it is paused, and can be played again if it is still there.
  func letGo(of recording: PlayableRecording) {
    if recording == current || recording == sampled { closeAudio() }
  }

  /// Stop `recording` if it is playing or paused, and forget all about it, since
  /// it is gone.
  func forget(_ recording: PlayableRecording) {
    if recording == sampled { stopVoiceSample() }
    if recording == current { stop() }
    places[recording] = nil
    lengths[recording] = nil
    failures.remove(recording)
  }

  /// Go on with `recording` as `other`, whose audio is the same and is in `file`,
  /// at the same place, and playing if it was.
  func handOver(_ recording: PlayableRecording, to other: PlayableRecording, in file: URL) {
    if let place = places[recording] { places[other] = place }
    if let length = lengths[recording] { lengths[other] = length }
    if isPlaying(recording) {
      play(other, in: file)
    } else if recording == current {
      closeFile()
      current = other
      self.file = file
    }
    forget(recording)
  }

  // MARK: - The audio

  private func open(_ file: URL, at place: TimeInterval, until end: TimeInterval? = nil) {
    openings += 1
    let opening = openings
    self.opening = opening
    audio.open(file, at: place, until: end) { [weak self] report in
      guard let self, self.opening == opening else { return }
      take(report)
    }
  }

  /// Close the file that is open, if any, which stops what is playing, and give
  /// the system's audio back.
  private func closeAudio() {
    closeFile()
    access.giveBack()
  }

  /// Close the file that is open, if any, which stops what is playing. The
  /// system's audio is kept for what is played next.
  private func closeFile() {
    isPlaying = false
    voiceSample = nil
    sampled = nil
    access.rest()
    guard opening != nil else { return }
    opening = nil
    audio.close()
  }

  /// Follow what becomes of the system's audio.
  private func take(_ news: AudioAccess.News) {
    switch news {
    case .granted: audio.play(at: (voiceSample == nil ? speed : .normal).rawValue)
    case .refused: fail()
    case .lost: pause()
    }
  }

  /// Show that the Recording whose file is open cannot be played, and let go of it.
  private func fail() {
    if let recording = sampled ?? current { failures.insert(recording) }
    closeAudio()
  }

  /// Follow what the audio tells of the file that is open.
  private func take(_ report: AudioReport) {
    if let sampled { return take(report, ofSampleIn: sampled) }
    guard let current else { return }
    switch report {
    case .length(let length):
      note(length, asLengthOf: current)
    case .time(let time):
      // One on its way when the Recording was paused or ended would take it back
      // a little, and then it would not begin again after its end.
      if isPlaying { places[current] = clamped(time, in: current) }
    case .ended:
      // At its end exactly, so that playing it again starts from the beginning.
      let end = length(of: current) ?? place(in: current)
      lengths[current] = end
      places[current] = end
      isPlaying = false
      access.rest()
    case .interrupted:
      pause()
    case .failed:
      fail()
    }
  }

  /// Follow what the audio tells while the file of `recording` is open for a Voice
  /// Sample, which changes nothing about where the Recording is.
  private func take(_ report: AudioReport, ofSampleIn recording: PlayableRecording) {
    switch report {
    case .length(let length): note(length, asLengthOf: recording)
    case .time: break
    case .ended, .interrupted: pause()
    case .failed: fail()
    }
  }

  private func note(_ length: TimeInterval, asLengthOf recording: PlayableRecording) {
    lengths[recording] = length
    if let place = places[recording] { places[recording] = clamped(place, in: recording) }
  }

  private func clamped(_ time: TimeInterval, in recording: PlayableRecording) -> TimeInterval {
    max(0, min(time, length(of: recording) ?? .infinity))
  }

  private func isAtEnd(_ recording: PlayableRecording) -> Bool {
    guard let length = length(of: recording) else { return false }
    return place(in: recording) >= length
  }
}
