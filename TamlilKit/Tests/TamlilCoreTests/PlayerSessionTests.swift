import Foundation
import Testing

import TamlilCore

/// Specify when Tamlil takes the system's audio and gives it back, and what is
/// heard when the system answers only after the person has done something else.
@MainActor
@Suite struct PlayerSessionTests {
  private let audio = FakeAudio()
  private let session = FakeAudioSession()

  private let meeting = PlayableRecording.entry(UUID())
  private let meetingFile = URL(filePath: "/meeting.m4a")
  private let memo = PlayableRecording.entry(UUID())
  private let memoFile = URL(filePath: "/memo.mp3")

  /// Open the app, which has a meeting of 100 seconds and a memo of 40.
  private func makePlayer(answeringLater answersLater: Bool = false) -> Player {
    audio.lengths = [meetingFile: 100, memoFile: 40]
    session.answersLater = answersLater
    return Player(audio: audio, session: session, settings: freshSettings())
  }

  // MARK: - Asking only when needed

  @Test func asksForTheAudioOnlyOnTheFirstPlay() {
    let player = makePlayer()
    #expect(session.requests.isEmpty)

    player.play(meeting, in: meetingFile)
    player.speed = .double
    player.play(meeting, in: meetingFile, from: 30)
    player.pause()
    #expect(session.isActive)
    player.resume()
    audio.pass(200)
    player.resume()

    #expect(audio.heard == meetingFile)
    #expect(session.requests == [.activate])
  }

  @Test func keepsTheAudioWhenSwitchingRecordings() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)

    player.play(memo, in: memoFile)
    #expect(audio.heard == memoFile)
    player.pause()
    player.play(meeting, in: meetingFile)

    #expect(audio.heard == meetingFile)
    #expect(session.requests == [.activate])
  }

  @Test(arguments: [true, false])
  func givesTheAudioBackWhenStopped(whilePlaying isPlaying: Bool) {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    if !isPlaying { player.pause() }

    player.stop()
    #expect(!session.isActive)
    player.stop()
    #expect(session.requests == [.activate, .deactivate])

    player.play(meeting, in: meetingFile)
    #expect(audio.heard == meetingFile)
    #expect(session.requests == [.activate, .deactivate, .activate])
  }

  @Test func givesTheAudioBackWhenPlayingFails() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)

    audio.report(.failed)

    #expect(player.hasFailed(meeting))
    #expect(session.requests == [.activate, .deactivate])
  }

  // MARK: - Before the system has answered

  @Test func isPlayingAtOnceAndHeardOnceTheAudioIsGranted() {
    let player = makePlayer(answeringLater: true)

    player.play(meeting, in: meetingFile)
    #expect(player.isPlaying(meeting))
    #expect(audio.heard == nil)

    session.answer()
    #expect(audio.heard == meetingFile)
  }

  @Test func takesASpeedAndAPlaceChosenBeforeTheAudioIsGranted() {
    let player = makePlayer(answeringLater: true)
    player.play(meeting, in: meetingFile)

    player.speed = .oneAndAHalf
    player.play(meeting, in: meetingFile, from: 30)
    #expect(audio.heard == nil)
    session.answer()

    #expect(audio.speed == 1.5)
    #expect(audio.time == 30)
    #expect(session.requests == [.activate])
  }

  @Test func staysSilentWhenPausedBeforeTheAudioIsGranted() {
    let player = makePlayer(answeringLater: true)
    player.play(meeting, in: meetingFile)

    player.pause()
    session.answer()
    #expect(!player.isPlaying)
    #expect(audio.heard == nil)
    #expect(session.isActive)

    player.resume()
    #expect(audio.heard == meetingFile)
    #expect(session.requests == [.activate])
  }

  @Test func givesTheAudioBackOnceGrantedWhenStoppedBefore() {
    let player = makePlayer(answeringLater: true)
    player.play(meeting, in: meetingFile)

    player.stop()
    #expect(session.requests == [.activate])
    session.answer()
    #expect(audio.heard == nil)
    #expect(session.requests == [.activate, .deactivate])
    session.answer()

    #expect(!session.isActive)
    #expect(player.current == nil)
  }

  @Test func hearsOnlyTheRecordingSwitchedToBeforeTheAudioIsGranted() {
    let player = makePlayer(answeringLater: true)
    player.play(meeting, in: meetingFile)

    player.play(memo, in: memoFile)
    #expect(audio.heard == nil)
    session.answer()

    #expect(audio.heard == memoFile)
    #expect(player.isPlaying(memo))
    #expect(session.requests == [.activate])
  }

  /// Guard both moments at which the person can play again after a stop: before
  /// the audio is granted, and while it is being given back.
  @Test(arguments: [true, false])
  func isHeardWhenPlayedAgainAfterAStop(beforeTheGrant isBeforeTheGrant: Bool) {
    let player = makePlayer(answeringLater: true)
    player.play(meeting, in: meetingFile)
    if !isBeforeTheGrant { session.answer() }
    player.stop()

    player.play(memo, in: memoFile)
    #expect(player.isPlaying(memo))
    #expect(audio.heard == nil)
    session.answer()
    if !isBeforeTheGrant { session.answer() }

    #expect(audio.heard == memoFile)
    #expect(session.isActive)
    #expect(
      session.requests == (isBeforeTheGrant ? [.activate] : [.activate, .deactivate, .activate]))
  }

  @Test func doesNotAskAgainWhenPausedWhileTheAudioIsGivenBack() {
    let player = makePlayer(answeringLater: true)
    player.play(meeting, in: meetingFile)
    session.answer()
    player.stop()
    player.play(memo, in: memoFile)

    player.pause()
    session.answer()

    #expect(session.requests == [.activate, .deactivate])
    #expect(audio.heard == nil)
  }

  // MARK: - Refusals

  @Test func cannotPlayARecordingWhileTheAudioIsRefused() {
    let player = makePlayer(answeringLater: true)
    session.isRefusing = true
    player.play(meeting, in: meetingFile)
    #expect(!player.hasFailed(meeting))

    session.answer()
    #expect(player.hasFailed(meeting))
    #expect(!player.isPlaying)
    #expect(player.current == meeting)
    #expect(audio.heard == nil)

    session.isRefusing = false
    player.resume()
    #expect(!player.hasFailed(meeting))
    session.answer()
    #expect(audio.heard == meetingFile)
    #expect(session.requests == [.activate, .activate])
  }

  @Test func ignoresARefusalAfterAPauseOrAStop() {
    let player = makePlayer(answeringLater: true)
    session.isRefusing = true

    player.play(meeting, in: meetingFile)
    player.pause()
    session.answer()
    #expect(!player.hasFailed(meeting))
    #expect(player.current == meeting)

    player.resume()
    player.stop()
    session.answer()
    #expect(!player.hasFailed(meeting))
    #expect(session.requests == [.activate, .activate])
  }

  /// Guard taking the refusal of an earlier play for that of the latest, which is
  /// asked for on its own.
  @Test(arguments: [true, false])
  func asksAgainAfterARefusalThatCameTooLate(bySwitching isSwitching: Bool) {
    let player = makePlayer(answeringLater: true)
    session.isRefusing = true
    player.play(meeting, in: meetingFile)
    if !isSwitching { player.pause() }
    let (latest, file) = isSwitching ? (memo, memoFile) : (meeting, meetingFile)
    player.play(latest, in: file)

    session.answer()
    #expect(player.isPlaying(latest))
    #expect(!player.hasFailed(meeting))
    #expect(!player.hasFailed(latest))
    session.isRefusing = false
    session.answer()

    #expect(audio.heard == file)
    #expect(session.requests == [.activate, .activate])
  }

  // MARK: - Interruptions

  @Test func asksAgainAfterAnInterruption() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    audio.pass(7)

    session.interrupt()
    #expect(!player.isPlaying)
    #expect(audio.heard == nil)
    #expect(!player.hasFailed(meeting))
    #expect(session.requests == [.activate])

    player.resume()
    #expect(audio.heard == meetingFile)
    #expect(audio.time == 7)
    #expect(session.requests == [.activate, .activate])
  }

  /// The system also takes the audio of an app that is left for long enough.
  @Test func asksAgainWhenTheAudioWasLostWhilePaused() {
    let player = makePlayer()
    player.play(meeting, in: meetingFile)
    player.pause()

    session.interrupt()
    player.resume()

    #expect(audio.heard == meetingFile)
    #expect(session.requests == [.activate, .activate])
  }

  /// Guard an interruption that is told before the grant it followed: the audio
  /// is not taken to be held.
  @Test func staysPausedWhenInterruptedBeforeTheAnswer() {
    let player = makePlayer(answeringLater: true)
    player.play(meeting, in: meetingFile)

    session.interrupt()
    #expect(!player.isPlaying)
    session.answer()
    session.answer()
    #expect(audio.heard == nil)
    #expect(session.requests == [.activate, .deactivate])

    player.resume()
    session.answer()
    #expect(audio.heard == meetingFile)
  }
}
