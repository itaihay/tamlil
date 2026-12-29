import Foundation
import TamlilCore
import Testing

/// Specify how Voice Samples are played beside the Recordings.
@MainActor
@Suite struct PlayingVoiceSamplesTests {
  private let audio = FakeAudio()
  private let session = FakeAudioSession()
  private let player: Player

  private let meeting = PlayableRecording.entry(UUID())
  private let meetingFile = URL(filePath: "/meeting.m4a")
  private let memo = PlayableRecording.unsaved(UUID())
  private let memoFile = URL(filePath: "/memo.mp3")

  private let first = VoiceSample(start: 20, end: 26, text: "שלום לכולם")
  private let second = VoiceSample(start: 40, end: 44, text: "אז נתחיל")

  /// Open the app, which has a meeting of 100 seconds and a memo of 60.
  init() {
    audio.lengths = [meetingFile: 100, memoFile: 60]
    player = Player(audio: audio, session: session, settings: freshSettings())
  }

  /// Guard the whole of one: only its own span, and nothing to be seen of it elsewhere.
  @Test(arguments: [true, false])
  func playsOnlyItsOwnSpan(ofASavedRecording isSaved: Bool) {
    let (recording, file) = isSaved ? (meeting, meetingFile) : (memo, memoFile)
    player.play(first, of: recording, in: file)
    #expect(audio.heard == file && audio.time == 20)
    #expect(player.isPlaying(first, of: recording))
    #expect(!player.isPlaying(second, of: recording))
    #expect(!player.isPlaying(first, of: isSaved ? memo : meeting))

    audio.pass(5)
    #expect(player.current == nil && !player.isPlaying)
    #expect(player.place(in: recording) == 0)
    audio.pass(5)
    #expect(audio.heard == nil && audio.time == 26)
    #expect(!player.isPlaying(first, of: recording))

    // Again, from its beginning.
    player.play(first, of: recording, in: file)
    #expect(audio.heard == file && audio.time == 20)
  }

  /// Guard the Recording that is playing, whichever it is: it waits at its place for the person.
  @Test(arguments: [true, false])
  func pausesARecordingAndLeavesItsPlace(whichIsTheSame isSame: Bool) {
    let (recording, file) = isSame ? (meeting, meetingFile) : (memo, memoFile)
    player.play(recording, in: file)
    audio.pass(7)

    player.play(first, of: meeting, in: meetingFile)
    #expect(player.current == recording && !player.isPlaying)
    #expect(audio.heard == meetingFile && audio.time == 20)
    audio.pass(10)
    #expect(audio.heard == nil)
    #expect(player.current == recording && !player.isPlaying)
    #expect(player.place(in: recording) == 7)

    player.resume()
    #expect(audio.heard == file && audio.time == 7)
    audio.pass(30)
    #expect(player.isPlaying(recording) && player.place(in: recording) == 37)
  }

  @Test func playsOneAtATime() {
    player.play(first, of: meeting, in: meetingFile)
    audio.pass(2)
    player.play(second, of: meeting, in: meetingFile)
    #expect(audio.heard == meetingFile && audio.time == 40)
    #expect(player.isPlaying(second, of: meeting) && !player.isPlaying(first, of: meeting))

    // What the first still had to say.
    audio.openings[0].report(.ended)
    #expect(player.isPlaying(second, of: meeting) && audio.heard == meetingFile)
    #expect(session.requests == [.activate])
  }

  /// Guard each way in which the person starts a Recording over a Voice Sample.
  @Test(arguments: [true, false])
  func stopsForARecording(fromALine isFromALine: Bool) {
    player.play(first, of: meeting, in: meetingFile)
    audio.pass(2)
    if isFromALine {
      player.play(meeting, in: meetingFile, from: 50)
    } else {
      player.play(meeting, in: meetingFile)
    }
    #expect(!player.isPlaying(first, of: meeting) && player.isPlaying(meeting))
    #expect(audio.time == (isFromALine ? 50 : 0))
    // Past where the Voice Sample would have ended.
    audio.pass(40)
    #expect(player.isPlaying(meeting) && audio.heard == meetingFile)
  }

  /// Guard the slider of the Recording, which moves nothing that is heard now.
  @Test func isNotMovedWithTheRecording() {
    player.play(meeting, in: meetingFile)
    player.play(first, of: meeting, in: meetingFile)
    player.move(to: 100, in: meeting)
    #expect(audio.time == 20 && player.isPlaying(first, of: meeting))
    player.move(to: 70, in: meeting)
    player.resume()
    #expect(audio.heard == meetingFile && audio.time == 70)
  }

  @Test func playsAtNormalSpeed() {
    player.speed = .double
    player.play(meeting, in: meetingFile)
    #expect(audio.speed == 2)
    player.play(first, of: meeting, in: meetingFile)
    #expect(audio.speed == 1)
    player.resume()
    #expect(audio.speed == 2)
  }

  // MARK: Stopping

  /// Guard leaving the list: silence, with other apps let go on unless a Recording is paused.
  @Test(arguments: [true, false])
  func stopsWhenItsScreenIsLeft(besideARecording isBesideARecording: Bool) {
    player.stopVoiceSample()
    #expect(session.requests.isEmpty)
    if isBesideARecording {
      player.play(meeting, in: meetingFile)
      audio.pass(7)
    }
    player.play(first, of: meeting, in: meetingFile)
    player.stopVoiceSample()
    #expect(audio.heard == nil && !player.isPlaying(first, of: meeting))
    #expect(session.isActive == isBesideARecording)
    #expect(player.current == (isBesideARecording ? meeting : nil))
    player.stopVoiceSample()

    player.play(meeting, in: meetingFile)
    #expect(audio.heard == meetingFile && audio.time == (isBesideARecording ? 7 : 0))
  }

  /// Guard leaving a list in which nothing was played: the Recording plays on.
  @Test func leavesARecordingAloneWithoutAVoiceSample() {
    player.play(meeting, in: meetingFile)
    player.stopVoiceSample()
    #expect(player.isPlaying(meeting) && audio.heard == meetingFile)
  }

  enum Interruption: CaseIterable { case leavingTheApp, headphonesUnplugged, phoneCall }

  @Test(arguments: Interruption.allCases)
  func stopsWhenInterruptedAndStaysSilent(_ interruption: Interruption) {
    player.play(meeting, in: meetingFile)
    audio.pass(7)
    player.play(first, of: meeting, in: meetingFile)
    switch interruption {
    case .leavingTheApp: player.pause()
    case .headphonesUnplugged: audio.report(.interrupted)
    case .phoneCall: session.interrupt()
    }
    #expect(audio.heard == nil)
    #expect(!player.isPlaying(first, of: meeting) && !player.isPlaying)
    #expect(player.current == meeting && player.place(in: meeting) == 7)

    player.play(second, of: meeting, in: meetingFile)
    #expect(audio.heard == meetingFile && audio.time == 40)
  }

  /// Guard the wait for the system's audio, in which the person changes their mind.
  @Test(arguments: [true, false])
  func followsWhatIsAskedBeforeTheAudioIsGranted(isStopped: Bool) {
    session.answersLater = true
    player.play(meeting, in: meetingFile)
    player.play(first, of: meeting, in: meetingFile)
    #expect(player.isPlaying(first, of: meeting) && audio.heard == nil)
    if isStopped { player.stopVoiceSample() }
    session.answer()
    #expect(audio.heard == (isStopped ? nil : meetingFile))
    #expect(session.requests == [.activate])
  }

  // MARK: Failures

  /// Guard both ways of failing: the person is told, and nothing seems to play.
  @Test(arguments: [true, false])
  func tellsWhenItCannotBePlayed(becauseTheAudioIsRefused isRefused: Bool) {
    player.play(memo, in: memoFile)
    if isRefused {
      session.interrupt()
      session.isRefusing = true
    } else {
      audio.lengths[meetingFile] = nil
    }
    player.play(first, of: meeting, in: meetingFile)
    #expect(player.hasFailed(meeting) && !player.hasFailed(memo))
    #expect(!player.isPlaying(first, of: meeting) && audio.heard == nil)

    session.isRefusing = false
    audio.lengths[meetingFile] = 100
    player.play(first, of: meeting, in: meetingFile)
    #expect(!player.hasFailed(meeting) && audio.heard == meetingFile)
  }
}

/// Specify what becomes of a Voice Sample whose Recording goes.
extension LibraryTests {
  @Test(arguments: [true, false])
  func stopsAVoiceSampleBeforeItsRecordingIsDeleted(whichIsPaused isPaused: Bool) async throws {
    defer { removeRoot() }
    let audio = FakeAudio()
    audio.usualLength = 100
    let player = Player(audio: audio, session: FakeAudioSession(), settings: freshSettings())
    let library = openLibrary(player: player)
    let entry = try await add(try recording("memo"), to: library)
    let file = try #require(library.audio(of: entry.id))
    if isPaused { player.play(.entry(entry.id), in: file) }
    let sample = VoiceSample(start: 1, end: 4, text: "שלום")
    player.play(sample, of: .entry(entry.id), in: file)
    #expect(audio.heard == file)

    try library.delete(entry.id)
    #expect(audio.file == nil && player.current == nil)
    #expect(!player.isPlaying(sample, of: .entry(entry.id)))
  }
}
