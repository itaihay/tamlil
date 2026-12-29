"""Change the app's source on the runner only (run in the repo's root), so that a test can drive it.

/tmp/shots/pick.txt   Add File takes the path in it, in place of the files picker. The file is used up;
                      without one, the real files picker opens.
/tmp/shots/hold-speakers.txt
                      While it exists, a Speaker Detection stands at 43% and only crawls. Once it is gone
                      the real engine does the work. Nothing about the engine is scripted.
/tmp/shots/sample-start.txt, sample-end.txt
                      The app writes when a Voice Sample began and how long it is, and when it stopped.
SEED (environment)    A folder whose Library and Unsaved replace those of the app at launch. Without it,
                      what is there is kept.
MODEL (environment)   "ready": the summary model counts as downloaded, so that the app does not ask."""

def change(path, *changes):
    s = open(path, encoding="utf-8").read()
    for old, new in changes:
        if s.count(old) != 1: raise SystemExit(f"{path}: {s.count(old)} times: {old!r}")
        s = s.replace(old, new)
    open(path, "w", encoding="utf-8").write(s)

change("Tamlil/TamlilApp.swift",
  ("  init() { Theme.inkBarTitles() }\n", '''  init() {
    Self.prepareForCapture()
    Theme.inkBarTitles()
  }

  private static func prepareForCapture() {
    let files = FileManager.default
    let support = URL.applicationSupportDirectory
    if ProcessInfo.processInfo.environment["MODEL"] == "ready" {
      let models = support.appending(path: "Models")
      try? files.removeItem(at: models)
      let id = SummaryModelOption.e4B.model.id
      let name = "\\(id.repository) \\(id.commit) \\(id.variant)".replacing("/", with: " ")
      let folder = models.appending(path: SummaryModelOption.e4B.name).appending(path: name)
      do {
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(id).write(to: folder.appending(path: "Model.json"))
      } catch {
        fatalError("no model: \\(error)")
      }
    }
    guard let seed = ProcessInfo.processInfo.environment["SEED"] else { return }
    try? files.createDirectory(at: support, withIntermediateDirectories: true)
    for name in ["Library", "Unsaved"] {
      let place = support.appending(path: name)
      let source = URL(filePath: seed).appending(path: name)
      try? files.removeItem(at: place)
      guard files.fileExists(atPath: source.path) else { continue }
      do {
        try files.copyItem(at: source, to: place)
      } catch {
        fatalError("no seed: \\(error)")
      }
    }
  }
'''))

change("Tamlil/LibraryScreen.swift", ("    isChoosing = true\n", '''    let waiting = URL(filePath: "/tmp/shots/pick.txt")
    guard let path = try? String(contentsOf: waiting, encoding: .utf8), !path.isEmpty else {
      isChoosing = true
      return
    }
    try? FileManager.default.removeItem(at: waiting)
    Task {
      try? await Task.sleep(for: .milliseconds(600))
      let picked = PickedRecording(URL(filePath: path), for: placeToAdd)
      checking = picked
      await check(picked)
    }
'''))

change("TamlilKit/Sources/TamlilCore/SpeakerDetection.swift",
  ("    guard let engine else { throw NoEngine() }\n", '''    var held = 0.43
    var ticks = 0
    while FileManager.default.fileExists(atPath: "/tmp/shots/hold-speakers.txt") {
      // Seldom, since a test waits for the app to be still.
      if ticks % 25 == 0 {
        report(held)
        held = min(held + 0.001, 0.6)
      }
      ticks += 1
      try await Task.sleep(for: .milliseconds(400))
    }
    guard let engine else { throw NoEngine() }
'''))
change("TamlilKit/Sources/TamlilCore/Player.swift",
  ("    voiceSample = (sample, recording)\n", """    voiceSample = (sample, recording)
    Self.noteForCapture("sample-start.txt", length: sample.end - sample.start)
"""),
  ("    voiceSample = nil\n    access.rest()\n    audio.pause()\n", """    if voiceSample != nil { Self.noteForCapture("sample-end.txt", length: 0) }
    voiceSample = nil
    access.rest()
    audio.pause()
"""),
  ("    voiceSample = nil\n    sampled = nil\n", """    if voiceSample != nil { Self.noteForCapture("sample-end.txt", length: 0) }
    voiceSample = nil
    sampled = nil
"""),
  ("    case .granted: audio.play(", """    case .granted:
      if voiceSample != nil { Self.noteForCapture("sample-granted.txt", length: 0) }
      audio.play("""),
  ("  private func isAtEnd(", """  private static func noteForCapture(_ name: String, length: TimeInterval) {
    try? "\\(Date().timeIntervalSince1970) \\(length)"
      .write(toFile: "/tmp/shots/\\(name)", atomically: true, encoding: .utf8)
  }

  private func isAtEnd("""))
print("patched")
