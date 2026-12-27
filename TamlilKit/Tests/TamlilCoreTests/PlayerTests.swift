import Foundation
import Testing

import TamlilCore

/// Specify what a person hears when they play Recordings, and what the screens
/// show of it.
@MainActor
@Suite struct PlayerTests {
  private let audio = FakeAudio()
  private let settings = freshSettings()

  private let meeting = PlayableRecording.entry(UUID())
  private let meetingFile = URL(filePath: "/meeting.m4a")
  private let memo = PlayableRecording.entry(UUID())
  private let memoFile = URL(filePath: "/memo.mp3")

  /// Open the app, which has a meeting of 100 seconds and a memo of 40.
  private func makePlayer() -> Player {
    audio.lengths = [meetingFile: 100, memoFile: 40]
    return Player(audio: audio, session: FakeAudioSession(), settings: settings)
  }

  // MARK: - One Recording

  @Test func isSilentUntilAskedToPlay() {
    let player = makePlayer()

    #expect(player.current == nil)
    #expect(!player.isPlaying)
    #expect(player.place(in: meeting) == 0)
    player.resume()
    player.pause()
    player.stop()
    #expect(audio.openings.isEmpty)
  }

  @Test func playsFromTheBeginningAndShowsHowFarItHasGot() {
    let player = makePlayer()

    player.play(meeting, in: meetingFile)
    #expect(audio.heard == meetingFile)
    #expect(audio.time == 0)
    audio.pass(7)

    #expect(player.current == meeting)
    #expect(player.isPlaying(meeting))
    #expect(player.place(in: meeting) == 7)
    #expect(player.length(of: meeting) == 100)
  }

  @Test func goesOnFromWhereItWasPaused() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(7)

    player.pause()
    #expect(audio.heard == nil)
    #expect(player.current == meeting)
    #expect(!player.isPlaying(meeting))
    audio.pass(5)
    #expect(player.place(in: meeting) == 7)

    player.resume()
    audio.pass(1)
    #expect(player.place(in: meeting) == 8)
    // It was never closed, so nothing had to be read again.
    #expect(audio.openings.count == 1)
  }

  /// Guard a time that was on its way when the person paused.
  @Test func staysAtItsPlaceWhilePaused() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(7)
    player.pause()

    audio.report(.time(6.9))

    #expect(player.place(in: meeting) == 7)
  }

  @Test func movesToAnyPointWhetherPlayingOrPaused() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)

    player.move(to: 50, in: meeting)
    #expect(player.isPlaying(meeting))
    audio.pass(1)
    #expect(player.place(in: meeting) == 51)

    player.pause()
    player.move(to: 20, in: meeting)
    #expect(audio.heard == nil)
    #expect(player.place(in: meeting) == 20)
    player.resume()
    audio.pass(1)
    #expect(player.place(in: meeting) == 21)
  }

  @Test func skipsBackAndForward() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(50)

    player.skip(by: -15, in: meeting)
    #expect(audio.time == 35)
    player.skip(by: 15, in: meeting)
    player.skip(by: 15, in: meeting)
    #expect(audio.time == 65)
    #expect(player.isPlaying(meeting))
  }

  @Test func skipsNoFurtherBackThanTheBeginning() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(7)

    player.skip(by: -15, in: meeting)

    #expect(player.place(in: meeting) == 0)
    #expect(audio.time == 0)
    #expect(player.isPlaying(meeting))
  }

  @Test func stopsAtTheEndWhenSkippingPastIt() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(95)

    player.skip(by: 15, in: meeting)

    #expect(player.place(in: meeting) == 100)
    #expect(!player.isPlaying)
    #expect(audio.heard == nil)
  }

  @Test func stopsAtTheEndAndThenBeginsAgain() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)

    audio.pass(200)
    #expect(player.current == meeting)
    #expect(!player.isPlaying)
    #expect(player.place(in: meeting) == 100)
    // The last time told before the end may come after it.
    audio.report(.time(99.9))

    player.resume()
    #expect(player.isPlaying(meeting))
    #expect(audio.time == 0)
    audio.pass(3)
    #expect(player.place(in: meeting) == 3)
  }

  /// Guard hearing the last words again.
  @Test func goesOnFromAPlaceChosenAfterTheEnd() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(200)

    player.skip(by: -15, in: meeting)
    #expect(!player.isPlaying)
    player.resume()

    #expect(audio.time == 85)
  }

  /// Guard a file whose header promises more than there is, or says nothing.
  @Test func beginsAgainAfterAnEndThatCameEarly() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(90)

    audio.report(.ended)
    #expect(!player.isPlaying)
    player.resume()

    #expect(audio.time == 0)
  }

  // MARK: - From a line

  /// Guard every state in which a line can be tapped: not yet played, playing,
  /// paused and at the end.
  @Test func playsFromAChosenTimeWhateverItWasDoing() {
    let player = makePlayer()

    player.play(meeting, in: meetingFile, from: 30)
    #expect(audio.heard == meetingFile)
    #expect(audio.time == 30)
    #expect(player.place(in: meeting) == 30)

    player.play(meeting, in: meetingFile, from: 12.5)
    #expect(player.isPlaying(meeting))
    #expect(audio.time == 12.5)

    player.pause()
    player.play(meeting, in: meetingFile, from: 60)
    #expect(audio.heard == meetingFile)
    #expect(audio.time == 60)

    audio.pass(200)
    #expect(!player.isPlaying)
    player.play(meeting, in: meetingFile, from: 95)
    #expect(audio.heard == meetingFile)
    #expect(audio.time == 95)
    #expect(audio.openings.count == 1)
  }

  @Test func takesOverFromAnotherRecordingAtAChosenTime() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(7)

    player.play(memo, in: memoFile, from: 20)

    #expect(audio.heard == memoFile)
    #expect(audio.time == 20)
    #expect(player.current == memo)
    #expect(player.place(in: meeting) == 7)
  }

  /// Guard which line a screen marks, also when it is of a Recording that is not
  /// heard but has a place.
  @Test func tellsTheLineHeardOnlyOfWhatIsPlayingOrPaused() {
    let player = makePlayer()
    let lines = [Segment(start: 2, end: 5, text: "כן"), Segment(start: 12, end: 15, text: "לא")]
    player.move(to: 12, in: meeting)
    #expect(player.index(heardIn: lines, of: meeting) == nil)

    player.play(meeting, in: meetingFile, from: 2)
    #expect(player.index(heardIn: lines, of: meeting) == 0)
    #expect(player.index(heardIn: lines, of: memo) == nil)
    // As the audio may tell it just after a move.
    audio.report(.time(1.9999))
    #expect(player.index(heardIn: lines, of: meeting) == 0)
    player.skip(by: 15, in: meeting)
    #expect(player.index(heardIn: lines, of: meeting) == 1)

    player.pause()
    #expect(player.index(heardIn: lines, of: meeting) == 1)
    player.move(to: 0, in: meeting)
    #expect(player.index(heardIn: lines, of: meeting) == nil)
    player.move(to: 100, in: meeting)
    #expect(player.index(heardIn: lines, of: meeting) == 1)

    player.stop()
    #expect(player.index(heardIn: lines, of: meeting) == nil)
  }

  // MARK: - Several Recordings

  /// Opening a Recording's screen asks for its length and shows its place.
  @Test func opensAnotherRecordingWithoutChangingWhatIsHeard() async {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(7)

    await player.learnLength(of: memo, in: memoFile)
    #expect(player.length(of: memo) == 40)
    #expect(player.place(in: memo) == 0)
    #expect(!player.isPlaying(memo))
    player.move(to: 30, in: memo)

    #expect(audio.heard == meetingFile)
    #expect(audio.time == 7)
    #expect(player.current == meeting)
    #expect(player.place(in: memo) == 30)
  }

  @Test func playsOneRecordingAtATimeAndKeepsThePlaceOfEach() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(7)

    player.move(to: 30, in: memo)
    player.play(memo, in: memoFile)
    #expect(audio.heard == memoFile)
    #expect(player.current == memo)
    #expect(!player.isPlaying(meeting))
    audio.pass(2)

    player.play(meeting, in: meetingFile)
    #expect(audio.heard == meetingFile)
    #expect(audio.time == 7)
    audio.pass(1)
    #expect(player.place(in: meeting) == 8)
    #expect(player.place(in: memo) == 32)
  }

  /// Guard news of a file that is no longer open, which may be on its way when
  /// the person switches.
  @Test(arguments: [
    AudioReport.time(60), .length(60), .ended, .interrupted, .failed,
  ])
  func ignoresWhatIsLeftToSayOfAnEarlierRecording(_ report: AudioReport) {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(7)
    player.play(memo, in: memoFile)
    audio.pass(2)

    audio.openings[0].report(report)

    #expect(player.isPlaying(memo))
    #expect(audio.heard == memoFile)
    #expect(player.place(in: memo) == 2)
    #expect(player.length(of: memo) == 40)
    #expect(player.place(in: meeting) == 7)
    #expect(player.length(of: meeting) == 100)
    #expect(!player.hasFailed(memo))
  }

  @Test func keepsItsPlaceWhenStopped() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(7)

    player.stop()
    #expect(player.current == nil)
    #expect(!player.isPlaying)
    #expect(audio.file == nil)
    audio.report(.time(9))

    player.play(meeting, in: meetingFile)
    #expect(audio.time == 7)
  }

  @Test func startsFromTheBeginningAfterTheAppWasClosed() {
    let closed = makePlayer()
    closed.play(meeting, in: meetingFile)
    audio.pass(7)

    let player = makePlayer()
    #expect(player.current == nil)
    player.play(meeting, in: meetingFile)

    #expect(audio.time == 0)
  }

  // MARK: - The speed

  @Test func offersTheFiveSpeeds() {
    #expect(PlaybackSpeed.allCases.map(\.label) == ["0.75×", "1×", "1.25×", "1.5×", "2×"])
    #expect(PlaybackSpeed.allCases.map(\.rawValue) == [0.75, 1, 1.25, 1.5, 2])
  }

  @Test func changesTheSpeedOfWhatIsPlayingAndOfEveryOther() {
    let player = makePlayer()
    #expect(player.speed == .normal)
    player.play(meeting, in: meetingFile)

    player.speed = .oneAndAHalf
    audio.pass(10)
    #expect(player.place(in: meeting) == 15)

    player.play(memo, in: memoFile)
    #expect(audio.speed == 1.5)
  }

  @Test func staysPausedWhenTheSpeedIsChanged() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    player.pause()

    player.speed = .double
    #expect(audio.heard == nil)

    player.resume()
    #expect(audio.speed == 2)
  }

  @Test func remembersTheSpeedAfterARestart() {
    makePlayer().speed = .threeQuarters

    let player = makePlayer()
    #expect(player.speed == .threeQuarters)
    player.play(meeting, in: meetingFile)

    #expect(audio.speed == 0.75)
  }

  // MARK: - Interruptions and failures

  /// Leaving the app is a pause, and returning to it asks for nothing.
  @Test func staysPausedAfterAnInterruptionUntilAskedToPlay() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(7)

    audio.report(.interrupted)
    #expect(!player.isPlaying)
    #expect(audio.heard == nil)
    #expect(player.current == meeting)
    #expect(!player.hasFailed(meeting))

    player.resume()
    #expect(audio.time == 7)
    #expect(audio.heard == meetingFile)
  }

  @Test func tellsWhenARecordingCannotBePlayedAndTriesAgain() {
    let player = makePlayer()
    audio.lengths[meetingFile] = nil

    player.play(meeting, in: meetingFile)
    #expect(player.hasFailed(meeting))
    #expect(!player.hasFailed(memo))
    #expect(!player.isPlaying)
    #expect(player.current == meeting)
    #expect(player.length(of: meeting) == nil)

    audio.lengths[meetingFile] = 100
    player.resume()
    #expect(!player.hasFailed(meeting))
    #expect(audio.heard == meetingFile)
  }

  @Test func keepsItsPlaceWhenItFailsPartway() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(7)

    audio.report(.failed)
    #expect(player.hasFailed(meeting))
    #expect(!player.isPlaying)

    player.play(meeting, in: meetingFile)
    #expect(audio.time == 7)
    #expect(player.isPlaying(meeting))
  }

  @Test func playsAnotherRecordingAfterOneFailed() {
    let player = makePlayer()
    audio.lengths[meetingFile] = nil
    player.play(meeting, in: meetingFile)

    player.play(memo, in: memoFile)

    #expect(audio.heard == memoFile)
    #expect(!player.hasFailed(memo))
  }

  /// Guard a place chosen before it is known how long the Recording is.
  @Test func takesAPlaceBeyondTheEndForTheEnd() async {
    let player = makePlayer()
    player.move(to: 500, in: memo)

    await player.learnLength(of: memo, in: memoFile)

    #expect(player.place(in: memo) == 40)
  }

  @Test func showsNoLengthForAFileThatCannotBeRead() async {
    let player = makePlayer()
    audio.lengths[memoFile] = nil

    await player.learnLength(of: memo, in: memoFile)

    #expect(player.length(of: memo) == nil)
    #expect(!player.hasFailed(memo))
  }
}
