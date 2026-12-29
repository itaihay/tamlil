# Keep the Speakers beside the Transcript, not in it

A **Labelling** is saved as its own file in the **Entry**'s folder, next to the **Transcript** it belongs to, and records which speaker models made it. The Transcript keeps its original **Segments** and gains the time of each word; labelled lines are worked out from the two when they are shown. This lets Speakers be detected on a finished Transcript, hidden without a trace, and detected again with other models without losing what the first ones found.

## Considered Options

- **Write the Speaker into each Segment, and save the split Segments.** Rejected: the original lines would be lost, and a second set of models would need a second copy of the text.
- **Save names and Merges over what was detected.** Rejected: a wrong Merge could then be undone only by detecting again.
- **Save only the Speakers, and detect again when the person changes their number.** Rejected: detection takes minutes, and people try more than one number. We save what each voice sounds like instead, although that can tell a person apart from others and is more private than a name.

## Consequences

- Names and Merges are kept apart from the detected Speakers, and each Labelling has its own.
- Transcripts saved before word times existed stay readable, but their Recording has to be transcribed again before its Speakers can be detected. The old Transcript stays until the new one is saved.
- An Entry's text is saved before its Speakers are detected, so a detection that fails, is cancelled or is interrupted costs only the labels.
- A **Recording** can have a Transcript per speech model ([ADR 0008](0008-offer-a-larger-speech-model.md)). Who speaks when is the same in each, so the Labelling of the one that is shown is copied to the one that is shown next, with its names and Merges, and nothing is detected again.
- A Labelling holds each voice as it was heard in each **Stretch**, with its voice embedding, and the Speakers are worked out from those and the number the person chose. The embeddings are backed up with the audio, and are never part of what is shared or exported. A Labelling from before they were saved has to be detected again for its number to change.
- The names and Merges made on the automatic number are kept when the person chooses another, and come back with it.
