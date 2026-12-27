# Download the summary model once the person agrees, not with the app

A **Summary** is written by a language model that runs on the phone. Apple's own model does not know Hebrew, so Tamlil brings one, and every model that writes usable Hebrew is 1 GB or more: the one used by default, Gemma 4 E4B, is 4.2 GB. Unlike the speech model, which is copied into the app at build time, this one is downloaded, and only after the person agrees to its size. Tamlil asks when the app first opens. The person can refuse, and is then asked only when they tap **Summary**. It comes over Wi-Fi alone: on cellular or a personal hotspot the download waits. The files come from one pinned commit of the model's Hugging Face repository and each is checked against a recorded SHA-256. Shipping gigabytes inside the app would make every hourly TestFlight build upload and install them again.

In Settings the person can choose Gemma 4 E2B instead, which is 2.6 GB and faster. Choosing it is agreeing to its size, which is shown beside it. Until it is there the other is used, and both then stay until the person deletes the one that is not in use.

## Considered Options

- **Ship it inside the app, as the speech model is.** Rejected for the build size above, although it would have made Summaries work with no internet ever.
- **Download it by itself on Wi-Fi when the app first opens.** This was the decision until 2026-12-27. Rejected since: gigabytes should not arrive on a phone unasked, least of all on that of a person who never wants a Summary.
- **Ask only when the first Summary is asked for.** Rejected: everybody would meet a long download at the moment they want a result. Asking at the first open as well spares those who agree then.
- **Allow cellular after a yes to it.** Rejected for simplicity: a download of this size belongs on Wi-Fi, and another choice would only complicate the question.
- **An Apple-hosted asset pack, or a server of our own.** Rejected: the first works only in TestFlight and App Store builds and needs an upload per model change, and the second means hosting multi-gigabyte downloads.

## Consequences

- Tamlil needs internet once before it can summarize, and has to say so wherever a Summary is asked for before the model is there.
- The app gains a downloader that checks free space, resumes and verifies. In the background it goes on under a continued-processing task, as a **Transcription** does, and not in a background session of the system's: the person sees how far it is, and one way of downloading serves both. Models from Hugging Face (#14) can build on it.
- Which model and which engine runs it are chosen by comparing candidates on real **Transcripts**, so both sit behind a seam and the pinned commit is expected to change.
- When an update pins another version of the model, a phone that has the old one downloads the new one by itself, since the person has agreed to have it. The old one keeps working until then.
