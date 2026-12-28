# Target iOS 27 only and rely on its long-running intent mode

Tamlil's Shortcuts action must run a **Transcription** to completion without opening the app, but before iOS 27 a background action is ended after about 30 seconds, which a few minutes of speech can exceed. We set the deployment target to iOS 27 and have the action do its work inside `LongRunningIntent.performBackgroundTask`, with no fallback for older systems, because the app is sideloaded onto a single iOS 27 phone and this removes both the time limit and any need to guess which **Recordings** are too long.

## Considered Options

- **Support iOS 17+ and hand long work to the foreground app** (`supportedModes` with `continueInForeground`, or the deprecated `ForegroundContinuableIntent`). Rejected: it switches apps mid-shortcut, needs a duration threshold derived from an unmeasured decode speed, and requires passing the result back to the waiting shortcut, all to serve devices that do not exist.
- **Reject Recordings above a fixed length in the action.** Rejected: the threshold would be a guess, and a failed action is a worse outcome than a slow one.

## Consequences

- Apple documents neither a maximum duration for a long-running intent nor the memory available to one. Both are measured on the phone as part of the initial app; if long Recordings turn out to be cut off, the foreground hand-off above becomes the follow-up.
- The action must report progress regularly throughout a Transcription, since the system may withdraw the extension from an intent that stops reporting. The engines say nothing in some of what they do, such as loading a model or first searching a **Stretch** for speech, so an action that has had nothing to report for 10 seconds reports a very small step all the same. An engine that hangs is therefore not ended by the system, but only by stopping the shortcut.
- Lowering the deployment target later means building the foreground hand-off first.
