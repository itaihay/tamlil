# Download the summary model when the app first opens, not with the app

A **Summary** is written by a language model that runs on the phone. Apple's own model does not know Hebrew, so Tamlil brings one, and every model that writes usable Hebrew is 1 to 3 GB. Unlike the speech model, which is copied into the app at build time, this one is downloaded when the app first opens: by itself on Wi-Fi, and on cellular only after the person agrees to its size. The files come from one pinned commit of the model's Hugging Face repository and each is checked against a recorded SHA-256. Shipping gigabytes inside the app would make every hourly TestFlight build upload and install them again.

## Considered Options

- **Ship it inside the app, as the speech model is.** Rejected for the build size above, although it would have made Summaries work with no internet ever.
- **Download it when the first Summary is asked for.** Rejected: the person would meet a long download at the moment they want a result.
- **An Apple-hosted asset pack, or a server of our own.** Rejected: the first works only in TestFlight and App Store builds and needs an upload per model change, and the second means hosting multi-gigabyte downloads.

## Consequences

- Tamlil needs internet once before it can summarize, and has to say so wherever a Summary is asked for before the model is there.
- The app gains a downloader that checks free space, resumes and verifies. Models from Hugging Face (#14) can build on it.
- Which model and which engine runs it are chosen by comparing candidates on real **Transcripts**, so both sit behind a seam and the pinned commit is expected to change.
- When an update pins another model, the one already on the phone keeps working until the new one has been downloaded.
