# Tamlil

Tamlil (תמליל) turns audio recordings into Hebrew text on the phone itself, and offers that ability to Shortcuts.

## Language

**Recording**:
An audio file that a person hands to Tamlil to be turned into text.
_Avoid_: Audio file, clip, audio, input

**Transcript**:
The text Tamlil produces from one **Recording**.
_Avoid_: Result, output, transcription

**Transcription**:
One run of turning a **Recording** into a **Transcript**, which progresses over time and can fail or be cancelled.
_Avoid_: Job, task, run

**Block**:
A fixed-length slice of decoded audio taken from a recording in order, existing only to bound how much audio is held at once.
_Avoid_: Chunk, piece, buffer

**Segment**:
A span of speech within a recording that has a start time and an end time and carries its own text.
_Avoid_: Chunk, line, cue

**Action**:
The ability Tamlil offers to Shortcuts: a shortcut hands it a **Recording** and receives the **Transcript** as text. Declared to the system as an App Intent, which is the framework's word for it and not the domain's.
_Avoid_: Shortcut, command, integration
