# Tamlil

Tamlil (תמליל) turns audio recordings into Hebrew text on the phone itself, and offers that ability to Shortcuts.

## Language

**Recording**:
An audio file that a person hands to Tamlil to be turned into text.
_Avoid_: Audio file, clip, audio, input

**Transcript**:
The text Tamlil produces from one **Recording** with one speech model. Text left by a **Transcription** that did not finish is not a Transcript, and is shown only as incomplete.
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

**Match**:
One place in a **Transcript** where the words a person searched for were spoken, one after the other. It may run from one **Segment** into the next.
_Avoid_: Hit, result, occurrence

**Action**:
The ability Tamlil offers to Shortcuts: a shortcut hands it a **Recording** and receives the **Transcript** as text. Declared to the system as an App Intent, which is the framework's word for it and not the domain's.
_Avoid_: Shortcut, command, integration

**Library**:
The **Recordings** a person chose to keep in Tamlil, each held once however often it is added, with its **Transcripts**, at most one per speech model.
_Avoid_: History, list, archive

**Entry**:
One **Recording**'s place in the **Library**: its name, the kept audio, its **Transcripts**, and where its **Transcription** stands.
_Avoid_: Item, row, record

**Folder**:
A named place in the **Library** that holds **Entries** and other Folders. An Entry or a Folder is in at most one Folder, and one that is in none is on the main page.
_Avoid_: Directory, group, category, album

**Tag**:
A short name a person puts on an **Entry** to find it, whatever its **Folder**, together with others that share it. An Entry can have any number of Tags, and a Tag exists only while some Entry has it.
_Avoid_: Label, category, keyword

**Speaker**:
One person heard in a **Recording**, known by a number given in order of first appearance, or by a name the person using Tamlil gives them. Neither means anything outside its own **Transcript**: Speaker 1 of two Recordings need not be the same person.
_Avoid_: Voice, participant, user

**Speaker Detection**:
Working out which **Speaker** spoke each part of a **Transcript**, either as the optional last part of a **Transcription** or later, on a finished Transcript. With Speakers shown, a **Segment** also ends where one Speaker stops and another carries on alone; speech over another Speaker who keeps talking does not end one.
_Avoid_: Diarization, speaker recognition, speaker identification

**Labelling**:
What one **Speaker Detection** found in a **Transcript**, with the names and **Merges** made since. A Transcript has at most one per set of speaker models, and reads the same as before when its Labelling is hidden.
_Avoid_: Diarization, speaker data, annotation

**Merge**:
A person's statement that two **Speakers** of a **Labelling** are one person, which can be taken back at any time.
_Avoid_: Join, combine, link

**Stretch**:
A few minutes of a **Recording**, taken in order and searched for **Speakers** on its own before they are matched with those of the other Stretches. Longer than a **Block**, and existing only to bound memory and the wait for progress or a cancellation.
_Avoid_: Window, chunk, section
