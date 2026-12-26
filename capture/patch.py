"""Change the app's source on the runner only (run in the repo's root), so that a test can drive it.

/tmp/shots/pick.txt   Add File takes the path in it. Something is presented and dismissed in place of the
                      files picker, and the file is handed over as that begins to close, as the picker
                      does. All after it is the app's own way to the New Recording sheet. The file is used
                      up; without one, the real files picker opens.
/tmp/shots/share.txt  The path in it arrives as if another app had shared it.
SEED (environment)    A folder to replace the Library with at launch, or "empty". Without it, it is kept.
HOLD_MODEL=1          The speech model is not loaded before /tmp/shots/go.txt exists.
Files in /tmp/shots/small are copied to the app's Documents, which Files then shows."""

def change(path, *changes):
    s = open(path, encoding="utf-8").read()
    for old, new in changes:
        assert s.count(old) == 1, f"{path}: {s.count(old)} times: {old!r}"
        s = s.replace(old, new)
    open(path, "w", encoding="utf-8").write(s)

change("Tamlil/TamlilApp.swift",
  ("  init() { Theme.inkBarTitles() }\n", '''  init() {
    Self.prepareForCapture()
    Theme.inkBarTitles()
  }

  private static func prepareForCapture() {
    let files = FileManager.default
    let small = URL(filePath: "/tmp/shots/small")
    for name in (try? files.contentsOfDirectory(atPath: small.path)) ?? [] {
      try? files.copyItem(
        at: small.appending(path: name), to: URL.documentsDirectory.appending(path: name))
    }
    guard let seed = ProcessInfo.processInfo.environment["SEED"] else { return }
    let support = URL.applicationSupportDirectory
    let library = support.appending(path: "Library")
    try? files.createDirectory(at: support, withIntermediateDirectories: true)
    try? files.removeItem(at: library)
    guard seed != "empty" else { return }
    do {
      try files.copyItem(at: URL(filePath: seed), to: library)
    } catch {
      fatalError("no seed: \\(error)")
    }
  }
'''),
  ("      .task { await SharedLine.loader.load() }\n", '''      .task {
        if ProcessInfo.processInfo.environment["HOLD_MODEL"] != nil {
          while !FileManager.default.fileExists(atPath: "/tmp/shots/go.txt") {
            try? await Task.sleep(for: .milliseconds(200))
          }
        }
        await SharedLine.loader.load()
      }
      .task {
        let file = URL(filePath: "/tmp/shots/share.txt")
        while !Task.isCancelled {
          if let path = try? String(contentsOf: file, encoding: .utf8), !path.isEmpty {
            try? FileManager.default.removeItem(at: file)
            Self.sharedRecordings.receive(URL(filePath: path))
          }
          try? await Task.sleep(for: .milliseconds(200))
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
      try? await Task.sleep(for: .milliseconds(400))
      let windows = UIApplication.shared.connectedScenes.compactMap {
        ($0 as? UIWindowScene)?.keyWindow
      }
      let standIn = UIViewController()
      standIn.view.backgroundColor = .systemBackground
      windows.first?.rootViewController?.present(standIn, animated: true, completion: nil)
      try? await Task.sleep(for: .milliseconds(900))
      standIn.dismiss(animated: true, completion: nil)
      let picked = PickedRecording(URL(filePath: path), for: placeToAdd)
      checking = picked
      await check(picked)
    }
'''))

# For the app's Documents to be in Files. The sharing of files is not what is looked at here.
change("Tamlil/Info.plist", ("<key>LSSupportsOpeningDocumentsInPlace</key>\n\t<false/>",
  "<key>LSSupportsOpeningDocumentsInPlace</key>\n\t<true/>\n\t<key>UIFileSharingEnabled</key>\n\t<true/>"))

# Slow enough to take pictures of.
change("Tamlil/StandInWriter.swift", (".milliseconds(200)", ".milliseconds(600)"), (".milliseconds(120)", ".milliseconds(300)"))
