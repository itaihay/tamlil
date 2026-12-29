# Detect Speakers a Stretch at a time and match them ourselves

**Speaker Detection** must handle a **Recording** of any length with up to 10 **Speakers**, but the engine's own speaker pass takes a whole Recording at once. We will run that pass over one **Stretch** of a few minutes at a time, take a voice embedding for each Speaker found in it, and group those embeddings across Stretches in our own code once the last one is done.

This is decided from reading sherpa-onnx 2.0.4, the version we pin. How accurate it is, and how fast on the phone, is not yet measured.

## Considered Options

- **Give the engine the whole Recording.** Rejected, because in 2.0.4:
  - it copies the samples internally, so an hour of audio needs about 460 to 690 MB, and the table of distances between voices it builds grows with the square of the length;
  - it ignores what its progress callback returns, so a pass cannot be cancelled once started;
  - it reports nothing during its first stage, while a long-running intent has to keep reporting (ADR 0001).
- **Limit the length of a Recording when Speaker Detection is on.** Rejected: long meetings are among the Recordings it is for.

## Consequences

- Audio in memory is bounded by the Stretch, not the Recording. Only the embeddings and the times of each Speaker's speech grow with length.
- Progress is reported, and a cancellation noticed, at least between Stretches. The Stretch must be short enough for both and long enough to hear each Speaker clearly; its length is set by measurement.
- The engine does not expose its clustering, so grouping the voices is ours to write. It needs no engine, so it belongs in `TamlilCore` and is tested with `swift test`.
- A mistake in matching across Stretches gives one person two numbers, or two people one. A person can undo the first mistake with a **Merge**, but not the second, so when in doubt the matching should keep two voices apart. This is the main accuracy risk.
- The number of Speakers is worked out automatically unless the person says how many there are at most. That number is used when we group the voices, and the engine is never given it: not everybody speaks in every Stretch, and the person can change it once they see the result. If fewer are heard than the person said, nobody is split to make up the number.
