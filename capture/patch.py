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

# DOWNLOAD (environment) says how the summary model comes. Without it, at once from the speech model's own
# files; "real" from the internet; "cellular", "slow", "lost" and "offline" as they say; "full" has no room.
import os
sizes = {n: os.path.getsize(f"Tamlil/Model/{n}") for n in ("joiner.int8.onnx", "tokens.txt")}
print("SIZES", sizes)
s = open("Tamlil/SharedSummaryModel.swift", encoding="utf-8").read()
import re
for n, size in sizes.items():
    s, count = re.subn(r'(sherpa-onnx/%s", size: )[0-9_]+' % re.escape(n), r"\g<1>%d" % size, s)
    assert count == 1
if "size: 1," in open("Tamlil/SharedSummaryModel.swift", encoding="utf-8").read(): print("NOTE the pinned sizes are not the real ones")
open("Tamlil/SharedSummaryModel.swift", "w", encoding="utf-8").write(s)
change("Tamlil/SharedSummaryModel.swift",
  ("ModelDownload(.summary, in: folder, from: NetworkModelSource()) {\n",
   """ModelDownload(.summary, in: folder, from: CaptureSource.source) {
      if CaptureSource.mode == "full" { return 1_000 }
      return"""),
  ("    let folder = directory\n", """    let folder = directory
    if CaptureSource.mode != nil {
      for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] {
        try? FileManager.default.removeItem(at: folder.appending(path: name))
      }
    }
"""))
with open("Tamlil/SharedSummaryModel.swift", "a", encoding="utf-8") as f: f.write("""
struct CaptureSource: ModelSource {
  static let mode = ProcessInfo.processInfo.environment["DOWNLOAD"]
  static var source: any ModelSource { mode == "real" ? NetworkModelSource() : CaptureSource() }
  func connections() -> AsyncStream<Connection> {
    AsyncStream { continuation in
      continuation.yield(
        Self.mode == "cellular" ? .cellular : Self.mode == "offline" ? .none : .wiFi)
    }
  }
  func bytes(at address: URL, from offset: Int64, allowingCellular: Bool)
    -> AsyncThrowingStream<Data, any Error>
  {
    AsyncThrowingStream { continuation in
      let task = Task {
        let file = URL(filePath: "/tmp/shots/model").appending(path: address.lastPathComponent)
        let data = try Data(contentsOf: file).dropFirst(Int(offset))
        guard let mode = Self.mode else {
          continuation.yield(Data(data))
          return continuation.finish()
        }
        let step = max(data.count / 60, 1)
        for (index, start) in stride(from: data.startIndex, to: data.endIndex, by: step).enumerated() {
          if mode == "lost", index == 20, offset == 0 { throw URLError(.networkConnectionLost) }
          continuation.yield(Data(data[start..<min(start + step, data.endIndex)]))
          try await Task.sleep(for: .milliseconds(mode == "lost" ? 40 : 500))
        }
        continuation.finish()
      }
      let watch = Task { if case .failure(let error) = await task.result { continuation.finish(throwing: error) } }
      continuation.onTermination = { _ in task.cancel(); _ = watch }
    }
  }
}
""")
