# Save to the Library only what the person chose to keep

Tamlil is gaining a **Library** of **Recordings** and their **Transcripts**. Only a Recording added on the main page is saved by itself. One shared from another app is an **Unsaved Recording**, kept outside the Library until the person saves or dismisses it, and the **Action** hands its Transcript to the shortcut and saves nothing. Sharing and shortcuts are quick ways to get text out, and saving on every use would fill the phone with audio nobody asked to keep.

## Considered Options

- **Save everything, including what the Action transcribes.** Rejected for the reason above, although it would have kept the text of a shortcut that fails after the Action.
- **Save the Transcript but not the audio for shared Recordings and the Action.** Rejected: entries without audio could not be played back or transcribed with another model.
- **List only the shared Recordings that had to wait, and lose the others when their screen closes.** Rejected: whether a Transcript survives would depend on what else was running when its Recording was shared.

## Consequences

- A shortcut that fails after the Action still loses the text.
- An Unsaved Recording, with its audio and its Transcript, outlasts its screen and the app being closed. It is deleted only when the person dismisses it, or once an Entry holds it.
- Tamlil holds the same audio once, in an Entry or as an Unsaved Recording. Sharing it again leads to the one there is, and adding it on the main page saves the Unsaved Recording.
- Unsaved Recordings are part of the phone's backup, as the Library is, although nobody chose to keep them: a new phone must not lose what the person has yet to decide on.
- Every shared Recording is listed on the main page as unsaved, whether or not it had to wait, so that no Transcript is lost and two Recordings shared a minute apart follow the same rules.
- An Unsaved Recording is not an Entry with a mark on it. It has no Folder, though it can have Tags, whose words help its Transcription, and a search of the Library does not find it, at the cost of a second store on disk.
- A Library Recording holds at most one Transcript per speech model, so each is stored with the model that made it. Transcribing again with the same model never adds a second one.
- A shared Recording is not transcribed until the person has chosen its options, and saving one that has not been started does not start it. Sharing takes one more tap for it, and a phone that is locked right after sharing has no Transcript later.
