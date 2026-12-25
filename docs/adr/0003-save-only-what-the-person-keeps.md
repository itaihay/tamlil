# Save to the Library only what the person chose to keep

Tamlil is gaining a **Library** of **Recordings** and their **Transcripts**. Only a Recording added on the main page is saved by itself. One shared from another app just shows its Transcript, with a button that saves both, and the **Action** hands its Transcript to the shortcut and saves nothing. Sharing and shortcuts are quick ways to get text out, and saving on every use would fill the phone with audio nobody asked to keep.

## Considered Options

- **Save everything, including what the Action transcribes.** Rejected for the reason above, although it would have kept the text of a shortcut that fails after the Action.
- **Save the Transcript but not the audio for shared Recordings and the Action.** Rejected: entries without audio could not be played back or transcribed with another model.

## Consequences

- A shortcut that fails after the Action still loses the text.
- The copy of a shared Recording has to outlast its Transcription, so that the button can still save the audio. It is deleted once its screen moves on, or when the app next starts.
- Saving a shared Recording whose audio already has an **Entry** adds nothing, and leaves that Entry as it is even if it has no Transcript yet.
- A Recording shared while another is being transcribed is queued, and may finish with nobody looking. Those are listed on the main page as unsaved until the person saves or dismisses them, so that no Transcript is lost.
- A Library Recording holds at most one Transcript per speech model, so each is stored with the model that made it. Transcribing again with the same model never adds a second one.
