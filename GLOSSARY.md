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

**Line**:
The order in which Tamlil does its heavy work, one piece at a time, whoever asked for it. That work is **Transcriptions**, **Speaker Detections** asked for later, and the writing of **Summaries**. The writing of **Spellings** comes after all of it.
_Avoid_: Queue, job list

**Block**:
A fixed-length slice of decoded audio taken from a recording in order, existing only to bound how much audio is held at once.
_Avoid_: Chunk, piece, buffer

**Segment**:
A span of speech within a recording that has a start time and an end time and carries its own text.
_Avoid_: Chunk, line, cue

**Match**:
One place in a **Transcript** where the words a person searched for were spoken, one after the other, or in a **Summary** where they were written. In a Transcript it may run from one **Segment** into the next.
_Avoid_: Hit, result, occurrence

**Action**:
An ability Tamlil offers to Shortcuts. One takes a **Recording** from a shortcut and hands back its **Transcript** as text, and another takes text and hands back its **Summary**. Declared to the system as an App Intent, which is the framework's word for it and not the domain's.
_Avoid_: Shortcut, command, integration

**Library**:
The **Recordings** a person chose to keep in Tamlil, each held once however often it is added, with its **Transcripts**, at most one per speech model.
_Avoid_: History, list, archive

**Entry**:
One **Recording**'s place in the **Library**: its name, the kept audio, its **Transcripts**, its **Summary** if it has one, and where its **Transcription** stands.
_Avoid_: Item, row, record

**Unsaved Recording**:
A **Recording** shared to Tamlil from another app that the person has neither saved nor dismissed yet, with its **Transcript** and its **Summary** if it has them. It is outside the **Library**, so it has no **Folder**, but it can have **Tags**, which it keeps when saving it makes it an **Entry**. It is not transcribed until the person says so.
_Avoid_: Shared recording, pending recording, inbox item, draft

**Summary**:
A short text Tamlil writes from a **Transcript**, or from text a shortcut hands to an **Action**, following a template, for a person who wants the gist without reading all of it. An **Entry** has at most one, and making it again replaces it.
_Avoid_: Abstract, recap, digest, notes

**Folder**:
A named place in the **Library** that holds **Entries** and other Folders. An Entry or a Folder is in at most one Folder, and one that is in none is on the main page.
_Avoid_: Directory, group, category, album

**Tag**:
A short name a person puts on an **Entry** or an **Unsaved Recording** to find it, whatever its **Folder**, together with others that share it. A Tag can hold words that help the **Transcription** of the **Recordings** that have it. A Recording can have any number of Tags, and a Tag stays until the person removes it, even when nothing has it.
_Avoid_: Label, category, keyword

**Spelling**:
A word of a **Tag** that is in English letters, written in Hebrew ones by its sound, which is how a speech model writes it. Tamlil works out up to three for each word, and the person can change them.
_Avoid_: Transliteration, translation, variant

**Speaker**:
One person heard in a **Recording**, known by a number given in order of first appearance, or by a name the person using Tamlil gives them. Neither means anything outside its own **Transcript**: Speaker 1 of two Recordings need not be the same person.
_Avoid_: Voice, participant, user

**Speaker Detection**:
Working out which **Speaker** spoke each part of a **Transcript**, either as the optional last part of a **Transcription** or later, on a finished Transcript. With Speakers shown, a **Segment** also ends where one Speaker stops and another carries on alone; speech over another Speaker who keeps talking does not end one. The person may say how many Speakers there are at most.
_Avoid_: Diarization, speaker recognition, speaker identification

**Labelling**:
What one **Speaker Detection** found in a **Transcript**, with the number of **Speakers**, the names and the **Merges** that the person has chosen. A Transcript has at most one per set of speaker models, and reads the same as before when its Labelling is hidden.
_Avoid_: Diarization, speaker data, annotation

**Merge**:
A person's statement that two **Speakers** of a **Labelling** are one person, which can be taken back at any time.
_Avoid_: Join, combine, link

**Voice Sample**:
A few seconds of a **Recording** in which one **Speaker** talks, played to help the person tell who that Speaker is.
_Avoid_: Sample, example, clip, snippet

**Stretch**:
A few minutes of a **Recording**, taken in order and searched for **Speakers** on its own before they are matched with those of the other Stretches. Longer than a **Block**, and existing only to bound memory and the wait for progress or a cancellation.
_Avoid_: Window, chunk, section
