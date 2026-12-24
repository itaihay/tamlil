# Tamlil

Tamlil (תמליל) turns audio recordings into Hebrew text on the phone itself.
The vocabulary is defined in [GLOSSARY.md](GLOSSARY.md) and the decisions in
[docs/adr](docs/adr).

## Requirements

- Xcode 27 with the iOS 27 simulator runtime. The app targets iOS 27 only.

## Fetch the speech model

The app bundles the ivrit-ai `zipformer2-66m-streaming-he` model (int8
sherpa-onnx export, about 72 MB, CC-BY-4.0). The model files are not in git,
so fetch them once after cloning:

```sh
./scripts/fetch-model.sh
```

This downloads four files from a pinned Hugging Face commit into
`Tamlil/Model` and checks each against its SHA-256. A file that does not match
is discarded and the script exits with an error. Running it again skips the
files that are already in place.

An app built without the model files still launches, and shows "The speech
model couldn't be loaded."

## Use

Tap **Choose Recording**, pick an m4a, mp3 or wav Recording from Files, and
its Transcript appears when the Transcription finishes: one line per Segment,
each prefixed with the time at which it starts, such as `[0:03]`, or
`[1:02:45]` past an hour. A Segment ends wherever the engine detects a pause, and
after 20 seconds of speech without one. Until then a progress bar shows how
much of the Recording has been processed, and **Cancel** stops the
Transcription and discards what was recognized so far.

A Recording with no speech in it shows "No speech found." One that cannot be
read as audio shows "This recording's format isn't supported."

Transcriptions run one at a time: one chosen here while a shortcut's is
running waits for it to end.

A Recording can also be shared to Tamlil from another app, such as Voice
Memos, Files or Mail: choose Tamlil in the share sheet, and the app opens and
starts the Transcription at once. Tamlil works on a copy of its own, which it
deletes afterwards. A Recording shared while a Transcription is running,
whether the screen or a shortcut started it, is refused with a message, and
the running one carries on.

**Copy** puts the Transcript on the clipboard exactly as it is shown, and
**Share** hands that same text to the system share sheet. The screen credits
the speech model and links to its page, as the model's CC-BY-4.0 licence
requires.

## Use from Shortcuts

Tamlil offers Shortcuts one Action, **Transcribe Recording**: a shortcut
hands it a Recording and receives the Transcript as text. **Include
Timestamps**, on by default, chooses between the timestamped lines the screen
shows and the same lines without the prefix.

The Action runs without Tamlil coming to the foreground, and without the
time limit an ordinary background Action has, because it does its work in
iOS 27's long-running mode (see
[ADR 0001](docs/adr/0001-ios-27-only-long-running-intent.md)). It reports how
far it has got throughout, which that mode requires and the Lock Screen
shows.

Stopping the shortcut cancels the Transcription. A Recording with no speech
in it yields empty text; one that cannot be read fails the Action with "This
recording's format isn't supported."; and a run the system ends early fails
with "Transcription was interrupted. Open Tamlil to transcribe this
recording."

The Action and the screen transcribe through the one transcriber, so their
Transcriptions never run at the same time: a shortcut run while the screen is
already transcribing waits its turn.

## Build and run

Open `Tamlil.xcodeproj`, choose the `Tamlil` scheme and an iOS 27 simulator,
and run. Or from the command line:

```sh
xcodebuild build -project Tamlil.xcodeproj -scheme Tamlil \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

The first build downloads the sherpa-onnx 2.0.4 and onnxruntime 1.28.2
frameworks. `TamlilKit/Package.swift` takes them as the iOS release archives
directly, not through the sherpa-onnx Swift package, whose macOS archives
SwiftPM refuses to extract.

## Test

The code lives in the local Swift package `TamlilKit`, in two targets, with a
thin app on top:

| Target | Holds | Tested with |
| --- | --- | --- |
| `TamlilCore` | Everything that needs no speech engine | `swift test` on the Mac |
| `TamlilEngine` | The only code that imports sherpa-onnx (iOS only) | The simulator |
| `Tamlil` (app) | The screen, and the bundled model | The simulator |

```sh
# Core, on the Mac, no simulator needed
(cd TamlilKit && swift test)

# Engine, on the simulator
(cd TamlilKit && xcodebuild test -scheme TamlilKit-Package \
  -destination 'platform=iOS Simulator,name=iPhone 17')

# App: proves the engine loads the model bundled into the app, and that the
# reference Recording in `fixtures` is transcribed to within a word-error
# tolerance of its expected Transcript. Fails unless the model has been
# fetched.
xcodebuild test -project Tamlil.xcodeproj -scheme Tamlil \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```
