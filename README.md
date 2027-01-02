# Tamlil

Tamlil (תמליל) turns audio recordings into Hebrew text on the phone itself.
The vocabulary is defined in [GLOSSARY.md](GLOSSARY.md) and the decisions in
[docs/adr](docs/adr).

## Requirements

- Xcode 27 with the iOS 27 simulator runtime. The app targets iOS 27 only.

## Fetch the models

The app bundles the ivrit-ai `zipformer2-66m-streaming-he` model (int8
sherpa-onnx export, about 72 MB, CC-BY-4.0), and two that tell Speakers apart:
pyannote segmentation 3.0 (int8, 1.5 MB, MIT) and WeSpeaker VoxCeleb ResNet34
(27 MB, CC-BY-4.0). The model files are not in git, so fetch them once after
cloning:

```sh
./scripts/fetch-model.sh
```

This downloads eight files from pinned Hugging Face commits into
`Tamlil/Model`, one of which it rewrites as text for the speech engine, and checks each
against its SHA-256. A file that does not match
is discarded and the script exits with an error. Running it again skips the
files that are already in place.

A build without one of the files that the engine requires fails, names the file and says to run
the script. That also happens in an older checkout when the app has come to need another file.

## Use

| The Library | In the dark | A Transcript | In the dark |
| --- | --- | --- | --- |
| <img src="docs/images/library.jpg" alt="The Library: Tags, Folders, and Recordings, one of them being transcribed" width="200"> | <img src="docs/images/library-dark.jpg" alt="The Library in the dark" width="200"> | <img src="docs/images/transcript.jpg" alt="A Transcript below the player, with the line being heard marked" width="200"> | <img src="docs/images/transcript-dark.jpg" alt="The Transcript in the dark" width="200"> |

Two colours have a job each. Blue is what can be tapped. Violet is what was said: a
Transcription that is running, a Match of a search, and a Recording that is not saved
yet.

### The Library

The main page is the Library: the Recordings you added or saved, each with its
Transcript. At the top is a row with your [Tags](#tags), once you use them. Below it
come the Recordings that were [shared to Tamlil](#sharing-a-recording-to-tamlil) and are
not saved, if there are any, then your [Folders](#folders), by name, and then the
Recordings that are in none, newest first. Search and **Add** are at the bottom, and
**Select** and a menu at the top.

While the Library is empty and nothing is unsaved, the page says instead what Tamlil does
and the three ways to bring a Recording in: a file, the share sheet of another app, and
Shortcuts. **Add File** is then the large button at the bottom, and **New Folder** is in the
menu at the top.

Each Recording has one Entry, named after its file until you rename it. It shows the
first words of its Transcript, when it was added, how long it is, and its Tags. A
finished one has no other mark, unless its [Speakers](#detecting-speakers-later) are still to be
detected. Any other says so at its end: **Not started**, **Waiting**, **Failed**,
**Cancelled**, **Interrupted**, or how far it is if it is running, in a violet band with
a line along its foot that grows. Recordings are transcribed one at a time in the order they
were added or started, whatever Folder they are in, and more can be added meanwhile. One that is
not started was [shared to Tamlil](#sharing-a-recording-to-tamlil) and saved before you chose its
options: open it and tap **Transcribe**.

What could not be done is said in a notice at the top of the list, or of whatever page is
open, and stays until you dismiss it. While the speech model is loading, or if it could
not be loaded, a notice in the Library says so.

### Adding a file

Tap **Add** (the plus at the bottom), choose **Add File**, and pick an m4a, mp3,
wav or opus Recording from Files, such as a voice message downloaded from WhatsApp. A
sheet over the Library shows its name, length and size, the Folder it will be saved in,
how many Recordings are ahead of it, if any are, and the options for its Transcription:

- **Timestamps** chooses whether each line of the Transcript has its time. It is on the
  first time.
- **Detect Speakers** labels each line with [who says it](#speakers). It is off the first
  time, and makes a Transcription take several times as long.
- **Number of Speakers** is there while **Detect Speakers** is on. If you know how many people
  talk, [choose it](#choosing-the-number-of-speakers), from 2 to 10. Otherwise leave it at
  **Automatic**, which it is each time, whatever you chose for the last Recording.

The first two start out as you chose them last. **Tags** puts [Tags](#tags) on the Recording, and
starts out empty each time. **Transcribe** saves the Recording and starts. **Cancel**, or swiping the
sheet down, saves nothing. Tamlil keeps its own copy, so the original can be moved or deleted.

A file whose audio is already in the Library is not saved again, whatever its
name: instead of the options, the sheet offers **Jump to Entry**, which opens the
Folder it is in and shows where it is. One that cannot be read as audio is refused with
"This recording's format isn't supported."

A file whose audio was [shared to Tamlil](#sharing-a-recording-to-tamlil) and is not saved
yet shows the options as usual, and adding it saves that Recording: it moves from **Not
Saved** to the Folder, with the options you chose, the Tags of both and the name of the file you
picked. If it
has its Transcript the button says **Save**, and nothing is transcribed again. Its Speakers stay as
they are, or are detected by the number you chose when you shared it. One that is
waiting or running keeps its place and its progress. One that is not started, failed, was
cancelled or was interrupted is transcribed after everything that is waiting.

### Reading

Tap an Entry to open it. Its name is the heading, with when it was added, how long it is,
its Folder and its Tags. Tap the name to rename it, and the Tags to change them. Below is
the [player](#playing), and then the text:

- **A finished one** has its Transcript, set in Frank Ruhl Libre. Each Segment is a
  paragraph with the time at which it starts beside it, such as `0:03`, or `1:02:45`
  past an hour. Tap the time to [play from there](#playing-from-a-line). A Segment ends
  wherever the engine detects a pause, and after 20 seconds of speech without one. Touch
  and hold it to select part of it and copy that as plain text. With [Speakers](#speakers)
  shown, a new paragraph also begins where one stops and another carries on. A Recording with
  no speech in it says "No speech found".
- **A running one** shows how far it is as a percentage and a bar, and none of the text.
  When it is finished, the whole Transcript appears, from its top.
- **A waiting one** says that it is waiting its turn. It and a running one have **Cancel
  Transcription** at the bottom, which discards whatever was recognized so far.
- **One that failed, was cancelled or was interrupted** says what happened, and that the
  Recording is safe. **Try Again** uses the saved audio and goes ahead of everything
  that is waiting.

A bar at the bottom of a Transcript has what can be done with it:

- **Copy** puts the text on the clipboard, with one Segment per line, or more where its
  [Speaker](#speakers) changes. With timestamps shown, each line starts with its time in
  brackets, such as `[0:03]`.
- **Share** hands the same lines to the system share sheet, in one of [three
  ways](#sharing-a-transcript).
- **Text Options** (the letters) shows or hides the timestamps and, if there are any, the
  [Speakers](#speakers), for this Entry alone, opens the list to [name
  them](#naming-the-speakers), and sets the **Text Size** of every Transcript, on top of the
  phone's own.

### Speakers

With **Detect Speakers** on, each line of the Transcript begins with the Speaker who says it,
such as **דובר 1:**. Where one Speaker stops and another carries on alone, a new line begins,
also without a pause between them, and its time is when that Speaker starts. While several talk
at once the line stays with whoever was already talking, so a "כן, כן" over somebody who goes on
does not break it. Speakers are numbered by the first line each one has. A Recording with one
Speaker is labelled too. The labels are in Hebrew, so that a line reads from right to left
wherever you paste it, and **Copy** and **Share** give them as they are on the screen:
`[0:03] דובר 1: שלום`, or `דובר 1: שלום` without timestamps. An answer of a word or two can still
end up in the line before it, when its change of voice is not heard.

The text comes first. It is saved as soon as it is recognized, and you can read, copy, share,
search and summarize it while Speakers are being detected. One bar shows how far both are
together, and the next Recording starts when both are done. **Cancel Speaker Detection**, above
the text, stops it and keeps the text.

If it fails, or is interrupted because Tamlil was closed or the system ended it, the text stays
and the page says "Speakers couldn't be detected". That Recording is not searched for Speakers
again by itself, but you can [ask for it](#detecting-speakers-later) once it is in the Library.

A Recording can be of any length. A long one is searched a few minutes at a time, and somebody
who speaks at the start and again at the end has one number. The bar can stand still for some
seconds as each of those parts begins. **Cancel Speaker Detection** counts at once, though the
next Recording starts only when the part in hand is done. At most 10 Speakers are told apart, or
as many as [you say there are](#choosing-the-number-of-speakers).
With more, voices that sound alike on the whole are joined first, and then those who say the least
are taken for the one they sound most like. When Tamlil is not sure that two voices are one person
it gives them two numbers, so somebody can have a second number for a part of what they say. You
can then [say how many people there are](#choosing-the-number-of-speakers), or [merge the
two](#merging-two-speakers).

**Speakers**, in **Text Options**, hides the labels and shows them again. Hiding them brings the
original lines back too, one per Segment. The page stays at about the same words, and so does a
search that is on. Below the last line stands which models detected the Speakers. All of it is
kept with the Transcript, which itself never changes ([ADR
0005](docs/adr/0005-keep-speakers-beside-the-transcript.md)).

#### Naming the Speakers

**Speakers**, below the player on the page of a labelled Transcript, opens a list of everyone who
has a line in it, by their numbers, each with something they said and a button to [hear
it](#hearing-the-speakers). From further down the text, **Name Speakers…** in **Text Options**
opens the same list. Tap one and type a name, and it takes the place of the number on all of their
lines at once: `[0:03] דנה: שלום`. **Copy** and **Share** give it too. It is saved when you tap
**Done** or go back. Clear the name, and the number is there again.

Two Speakers can have the same name and stay two. The list shows the number beside a name, to tell
them apart. Names are kept with the Transcript they were given in, also while the labels are
hidden, and mean nothing in any other. A Recording that was [shared](#sharing-a-recording-to-tamlil)
has the same list, and its names are saved with it, or gone once it is dismissed. A name is not
found by a search, since nobody said it. A new [Summary](#summaries) uses it while the labels are
shown. If a name can't be saved, for want of space, Tamlil says so and everyone is called what they
were.

#### Choosing the number of Speakers

If you know how many people talk, choose it in **Number of Speakers**: **Automatic**, which is what
you get at first, or 2 to 10. You can do so before the Speakers are detected, with the options for
[a file](#adding-a-file) or [a shared Recording](#sharing-a-recording-to-tamlil), or when you [detect
them later](#detecting-speakers-later). The first labels go by it then. It is saved with the
Recording, so a second try goes by it too.

You can also choose or change it afterwards, at the top of the list of
[**Speakers**](#naming-the-speakers), which shows the number you chose before. The
voices are put together anew and all lines change at once, without searching the audio again, so you
can try one number after another. It holds for every Transcript of the Recording, and is kept with
them.

The number is a maximum. If fewer people were heard, nobody is divided to make it up, and the list
says "Only 3 speakers were heard." With a low number even two voices that sound different are put
together, and those can be two people.

A name goes to whoever says most of what that Speaker said. If two named Speakers become one, the
name of the one who talks more stays. [Merges](#merging-two-speakers) are undone. **Automatic**
brings back the first Speakers with their names and Merges, and a name you gave meanwhile goes to a
Speaker who has none there. If you chose a number before they were detected, it shows those who would
have been found without one. If the number can't be saved, Tamlil says so and nothing changes.

For this Tamlil keeps what each voice sounds like, as numbers, beside the audio of the Recording and
in the phone's backup. They are never in what you copy, share or export, nor in a
[Summary](#summaries).

An Entry whose Speakers were detected by an earlier version of Tamlil has none of that. Choose a
number there, and Tamlil asks whether to detect the Speakers again, for which it has to listen to the
Recording once more. Tap **Detect Again**, and the Entry goes behind everything that is waiting, as
when you [detect Speakers later](#detecting-speakers-later). The Speakers you have stay until the new
ones are saved, also if it fails, is cancelled or is interrupted, and **Detect Speakers** above the
text then tries again with the same number. Once it is done, the names have gone to whoever says most
of the same and Merges are undone, and from then on the number changes at once. **Automatic** can't
bring those Merges back. A [shared Recording](#sharing-a-recording-to-tamlil) from an earlier version
has to be saved to the Library first.

#### Hearing the Speakers

To hear who somebody is, tap the play button beside them in the list of
[**Speakers**](#naming-the-speakers). It plays a Voice Sample: a few seconds of the Recording in
which they talk, whose text is what the row shows. Tap a Speaker, and below the field for the name
are up to three of them, from different parts of the Recording, which you can play while you type.
Those who are [offered as the same person](#merging-two-speakers) have a play button too.

A Voice Sample is 3 to 10 seconds of one of the Speaker's longest lines, where nobody else talks if
there is such a place. A longer line is cut in a pause. Whoever says only a word or two has that as
their Voice Sample, and a merged Speaker has those of all their lines.

Voice Samples play at normal speed, one at a time. A Recording that is playing is paused, and goes
on from the same place once you press play there. Tap the button again to stop, or go back, close
the list or leave Tamlil. Nothing is saved for them.

#### Merging two Speakers

If somebody was detected as two Speakers, open one of them in the list of
[**Speakers**](#naming-the-speakers), tap **Same person as…** and choose the other, who is shown
with their number, their name and something they said. All lines change at once. The others stay
listed for the next Merge, as somebody is often heard as three or four.

The merged Speaker has the lower of the two numbers, and that Speaker's name if there is one, or
else the other's. Everyone else keeps their number, so there can be a gap: 1, 2, 4. A line that was
divided only between the two is one line again, and when they talk at once that counts as one
person talking.

Below **Also detected as**, the screen of a merged Speaker lists who is merged with them.
**Separate**, beside each, takes that one out again, in any order, with the lines, number and name they had before. A name you give to a
merged Speaker, or clear, is that of the Merge: once the last is separated, each is called what they
were before it.

Merges are kept as names are: with the Transcript, apart from what was detected, and with a shared
Recording too. They last until you choose another [number of
Speakers](#choosing-the-number-of-speakers), and those made on **Automatic** come back with it. If
one can't be saved, Tamlil says so and nobody is merged.

#### Detecting Speakers later

An Entry that has its Transcript but no Speakers offers **Detect Speakers** in the menu at the
top of its page (the three dots), so forgetting the option when you add a file costs nothing. If
detection failed, was cancelled or was interrupted, the same button is also right above the text.

The first time, a small screen asks only for the
[**Number of Speakers**](#choosing-the-number-of-speakers), which begins at **Automatic**. Tap
**Detect Speakers** there to start, or **Close** to start nothing. After a failure, a cancellation
or an interruption the button starts at once, with the number you chose before.

The Entry goes behind everything that is waiting. Its row and its page say that it is waiting,
and then how far it is, and **Cancel Speaker Detection** on the page works in both. Meanwhile you
can read, copy, share and play it as before. The text is not recognized again: only the saved
audio is searched for Speakers. One that is waiting is still waiting after Tamlil was closed, and
goes on by itself.

An Entry from a version of Tamlil that did not keep the time of each word is transcribed again
first, by the same button. The text you have stays until the new one is saved. If that fails, or
you cancel it before then, nothing has changed.

A [shared Recording](#sharing-a-recording-to-tamlil) that is not saved does not offer it. Save it
to the Library first. While it is [transcribed again](#transcribing-again), it has to wait for
that to end.

### Transcribing again

Choose **Transcribe Again** in the menu at the top of a finished Recording to have it transcribed
once more by the same model, next in turn, with the
[words](#words-that-help-transcribe) that its Tags have now. The new Transcript takes the place of
the old one once it is there. If no speech is found this time, the old one stays.

Once the [larger speech model](#settings) is on the phone, a line under the player of a
finished Transcript names the model that made it and how long that took. Tap it and choose
**Transcribe with** the other model to have a second Transcript made, next in turn. You can go
on reading meanwhile. The page and the row in the list say how far it is, and **Cancel** stops
it.

The new Transcript is shown once it is there, and the first is kept: tap the same line to
switch between them. A search, **Copy**, **Share** and a new Summary use the one that is shown.
[Speakers](#speakers) that were detected are shown in every new Transcript, without detecting them
again, and so are their names and merges. While they are still being detected, no other Transcript can be
asked for.

If it fails, the page says why and the Transcript stays as it was. If Tamlil is closed
meanwhile, it is not taken up again.

### Sharing a Transcript

**Share** opens a menu, for a Recording that is saved and for one that is not. All it offers
follows what is on screen, with or without timestamps and Speakers:

- **Text** is the text that **Copy** gives.
- **TXT File** is that text as a file named after the Recording, to save in Files or to send.
  A character that a file name cannot have becomes a hyphen.
- **Text with Summary Instructions** has instructions in Hebrew above the text, for Claude,
  ChatGPT or another app to answer with a Summary. It has the same parts as those that
  Tamlil [writes itself](#summaries).

Tamlil sends nothing itself. Only the app you pick in the share sheet receives the text, and
what that app does with it is up to its own terms.

### Searching

To find an Entry, type in the search field at the bottom. It looks through the names of
all Entries in the Folder that is open and in its inner Folders, or in the whole Library
on the main page, and the Transcripts and [Summaries](#summaries) of the finished ones
as you type. It lists what it finds newest first, with the name of each one's Folder if
they are in several. An Entry whose Transcript has the words shows the first line where
they were said, with its time beside it, and the number of Matches. Tap it to open the
Transcript at that line with the search already on. An Entry found only by its Summary
shows the line of the Summary, marked **From the summary**, and opens on the Summary
with the words highlighted. An Entry found only by its name opens at the top as usual,
and going back returns to the results. With [Tags](#tags) picked, only the Entries that
have them are searched. The names of Tags are not.

To search one Transcript, also one of a Recording that is not saved, tap
the magnifying glass above it. The search opens at the bottom, in place of the
bar with **Copy** and **Share**, and stays above the keyboard while you type. Every
Match is marked in light violet and the current one in solid violet, with a count
such as "2 of 7" and arrows to the previous and the next, which go around at either
end. The cross closes the search and brings the bar back. While the Recording plays, the
line being heard stays marked in blue, and the text stays with the search. There is no
search in text that is still being recognized.

Both searches follow the same rules:

- Letters are found anywhere in a word, so "שלום" finds "השלום", and also "תשלום".
- Several words are found only as one phrase, in the order typed, even if a pause split
  it across lines. In a Summary the phrase has to be in one line.
- Punctuation, vowel points and upper or lower case make no difference, a hyphen is the
  same as a space, and a final letter is the same as its ordinary form.
- In a Transcript only what was said is searched, and not the timestamps or the Speakers.

### Renaming, deleting and doing several at once

To rename an Entry, touch and hold it in the list, or tap its name on its own page, and
choose **Rename**. The menu at the top of that page has it too. This works at any time,
and does not disturb a Transcription that is waiting or running. Two Entries may have
the same name.

To delete an Entry, swipe its row to the left, or touch and hold it, and choose
**Delete**. Once you confirm, its audio and Transcripts are removed for good. If
it was waiting or being transcribed, its Transcription is cancelled and the next
one starts. The original file is not touched, and can be added again as new.

To do something with several at once, tap **Select**, then the Entries and Folders
you want or **Select All**, and choose **Move**, **Tags** or **Delete** at the bottom.
**Delete** asks once for everything, and says how many Recordings will be gone for
good. If a Folder among them holds anything, you choose whether to keep that.

### In the background

Transcriptions carry on when you switch to another app or lock the phone, until
every Recording has had its turn. The system shows their progress meanwhile, with a
way to cancel. It may also end them early, for instance when resources run
short, and does not tell Tamlil which of the two happened. Either way the Recording
being transcribed is marked as interrupted, or keeps its text without
[Speakers](#speakers) if only those were missing, and those waiting continue when you
open Tamlil again. If the system declines to run Tamlil in the background at
all, Transcriptions run while the app is open. Closing Tamlil in the app
switcher stops them.

The Library is still there after the app is closed, and is part of the
phone's backup. Entries that were waiting continue at the next launch. One
that was being transcribed is marked as interrupted and left until you try it
again, so that a file which crashes the app cannot do so at every launch.
[ADR 0004](docs/adr/0004-keep-each-entry-in-a-folder.md) describes how it is
stored.

After an update from a version that did not show them, the lengths and first words of
the Recordings you already have appear by themselves shortly after Tamlil is opened.
Nothing is transcribed again.

### Sharing a Recording to Tamlil

A Recording can also be shared to Tamlil from another app, such as Voice Memos,
Files or Mail: choose Tamlil in the share sheet, and the app opens and asks how to transcribe
it. The screen has what the sheet for [a file](#adding-a-file) has: **Timestamps** and
**Detect Speakers**, as you chose them last, **Number of Speakers** while that is on, which starts
out as **Automatic**, and **Tags**, which starts out empty. Nothing starts
before you tap **Transcribe**. If you tap **Close** or swipe the screen down instead, the
Recording is listed under **Not Saved** as **Not started**, also after Tamlil was closed. Tap it
there to choose the options and start it.

**Transcribe** starts it at once or, if anything else is waiting or running, in its turn, and
opens the page of the Recording. That is like the page of an Entry, called **Unsaved**, with the
same progress, **Cancel Transcription** and **Try Again**, which starts at once with the options
you chose. Below its name are when it arrived, its length and, in violet, **Not saved**. The page
of another Recording that is not saved makes way for it.

If you were choosing the options for a file, naming, moving or deleting an Entry or a Folder,
or renaming or removing a Tag when the Recording arrived, that is closed and nothing changes. The
list of Tags is closed too, and what you had already tapped there stays. Only words of a Tag
that you have typed stay open until you save or cancel them, and the screen comes after that.

If you share another Recording while the screen is open, what you are choosing there stays, and
the new one waits in the list as **Not started**. You can start several one after another, also
while Tamlil is busy. They are transcribed in the order you started them, behind the Recordings and
Summaries that were already waiting, and until its turn comes the page of each says "Waiting its
turn". Cancelling or dismissing one, or one that fails, starts the next and leaves the rest waiting.
They go on while you are in another app.

Tamlil holds the same audio only once. If you share a Recording that it has already, in the
Library or under **Not Saved**, that one opens, whatever either is called, and nothing is
transcribed or listed again. If that one failed or was cancelled, you can **Try
Again** there, and if it is not started, **Transcribe**.

An Unsaved Recording is not in the Library (see [ADR
0003](docs/adr/0003-save-only-what-the-person-keeps.md)), but it is kept until you save or
dismiss it. You can leave its page at any time, and nothing is lost: it is on the main page
under **Not Saved**, below your Tags and above your Folders, newest first, and its row shows
what that of an Entry does. Tap it to open it again. The section is not there while you
search or have a Tag picked, and a search does not look through it. Such a Recording has no
Folder and cannot be renamed, but it can have [Tags](#tags): choose them before it starts, tap
**Add Tags** on its page, or touch and hold its row. It keeps them when you save it.
**Select** and **Select All** leave it out.

- To save it, tap **Save to Library** on its page, the blue button at the bottom, or touch and
  hold its row and choose it there. It becomes an Entry on the main page, dated now, with its
  audio, its Transcript with its [Speakers](#speakers) and its [Summary](#summaries), and nothing
  is transcribed again. The page stays open where you are, as that of the Entry. Beside **Summary** or
  **Cancel Transcription** there is only room for the first word of the button's name. A
  Recording with no speech in it can be saved too. If the phone is too full, a notice says so
  and the Recording stays unsaved.
- You need not wait for the Transcript to save it. One that is waiting keeps its place, and
  one that is being transcribed goes on in the Entry, with its progress.
  One that failed, was cancelled or was interrupted becomes an Entry in that state, for you
  to **Try Again** later. Saving never starts one: if it is not started, neither is its Entry,
  whose page has a **Transcribe** button that asks for the options.
- To dismiss it, tap **Dismiss** (the bin at the top of its page), or swipe its row to the
  left or touch and hold it. Its audio, Transcript and Summary are removed for good. Tamlil
  asks first if it is being transcribed or has its Transcript, and not if it is not started or
  still waiting.
- To do either with all of them, tap the menu beside **Not Saved**. **Save All** makes an Entry
  of each, whether or not it has been transcribed, and they keep their order. If some cannot be
  saved, they stay, and one notice says so. **Dismiss All** always asks first, once, and says how
  many Recordings and texts would be lost.

It is still there after the app is closed or the phone restarted, and is part of the phone's
backup. Those that were waiting go on at the next launch, in one order with the Entries that
were. One that was being transcribed is then marked as interrupted and left until you try it
again, as an Entry is. One that was shared and not listed yet when the app was closed is listed
at the next launch, as not started. If the app is closed again while it looks at that one, which
may be what crashed it, it is listed all the same, and looked at only once you start it or save it.

An earlier version of Tamlil started a shared Recording at once. Those that were waiting when you
updated go on with the options they had.

A file that cannot be read as audio is listed as **Failed**, and its page opens without asking for
any options. It says why, and all there
is to do is to dismiss it. If the phone is too full to keep what you share, a notice names
it and nothing is listed: free some space, and share it again.

### About

**About**, in the menu at the top of the Library and of every Folder, credits the speech
model and links to its page, as the model's CC-BY-4.0 licence requires, and says whether it
is loaded. It credits the two models that detect [Speakers](#speakers), as their licences
require, and does the same for the [summary model](#summaries) that is in use, and says
whether that is downloaded, and for the [larger speech model](#settings) once you choose it.
It says that Tamlil sends nothing to a server, and leads to
[Shortcuts](#use-from-shortcuts). It also credits Frank Ruhl Libre, the typeface of the
Transcripts, which the app carries under the SIL Open Font License.

### Summaries

A finished Transcript with speech in it can be summarized in Hebrew: tap **Summary**, in
the bar beside **Copy** and **Share**. Tamlil asks first, and you can say in a few words what
the Recording was, which helps it to get names and terms right. A percentage and a
bar show how far it is, and the Summary appears once all of it is written, from its top.
**Cancel Summary** stops it.

While the [Speakers](#speakers) are shown, the Summary is made from the text with their names, or
their numbers, so that it can say who decided or promised something. If one of them has only a
number, the question also offers **Name Speakers…**. That opens [the list of
them](#naming-the-speakers) and starts nothing: tap **Summary** again when you are done. With the
Speakers hidden, or never detected, the Summary is made from the text alone. If you name or merge
Speakers later, a Summary you have stays as it is until you tap **Summarize Again**.

You can close the sheet meanwhile, or leave the app: a Summary waits its turn and is made
in the background as a Transcription is, and its Entry says so in the list. One that is
cut off by closing Tamlil is not taken up again. From then on **Summary** shows what was
saved, to read, **Copy** or **Share**. **Summarize Again**, at the top of it, asks once more
and shows the old Summary until the new one replaces it.

The Transcript of an [Unsaved Recording](#sharing-a-recording-to-tamlil) can be summarized in
the same way without saving it, and the Summary is kept with it. **Save to Library** puts it in the
new Entry with what you said of the Recording, and one that is still being made goes on there.
Dismissing the Recording stops its Summary, and nothing of it is kept.

If the model can't be loaded, for instance because the phone is short of memory, Tamlil says
so and the Entry stays as it was. While Tamlil is in the background, iOS does not let it use
the graphics processor, so a Summary goes on more slowly there.

The model for Summaries, Gemma 4 E4B, is 4.2 GB and not part of the app ([ADR
0007](docs/adr/0007-download-the-summary-model.md)). [Settings](#settings) has a smaller one
to choose instead. Tamlil asks whether to download it when it is first open. With **Not
Now** it does not ask again by itself, and nothing is downloaded. For as long as the model
is not on the phone, **Summary** offers the download instead of a Summary. It is only ever
downloaded on Wi-Fi, and never over cellular or a personal hotspot: elsewhere it waits, and
starts by itself once there is Wi-Fi.

The download goes on when you switch to another app or lock the phone, and the system shows
its progress meanwhile, as for a Transcription. If the system ends it early, or you stop it
there, it goes on from the same place when you come back to Tamlil. [Settings](#settings)
shows how far it is, and so do **Summary** and **About** while there is no other model on
the phone, and the phone does not lock by itself while Tamlil is open. **Cancel Download**
ends it for good and deletes what has arrived. Every file is checked before it is used, and
after that no internet is needed.

A shortcut can have any text summarized, with [Summarize Text](#summarize-text).

### Settings

**Settings**, in the menu at the top of the Library and of every Folder, is where you choose
the model that transcribes and the one that writes Summaries. Recordings are transcribed with
one of these:

- **Zipformer** is fast and part of Tamlil, and is used unless you choose the other.
- **Whisper large-v3 turbo** makes fewer mistakes but is slower. It is 1.6 GB, and is
  downloaded when you choose it, by the same rules as the model for [Summaries](#summaries)
  ([ADR 0008](docs/adr/0008-offer-a-larger-speech-model.md)). Until it is there, Recordings
  are transcribed with Zipformer. It hears up to half a minute at a time, and its times of words
  are estimates.

The choice is for every Transcription asked for from then on, also by a shortcut, and one that
is waiting or running keeps the model it was asked for with. While Tamlil is in the
background, iOS does not let it use the graphics processor, so the larger model is slower
still there. To compare the two, [transcribe a Recording again](#transcribing-again).

Summaries are written with one of these:

- **Gemma 4 E4B** writes better Summaries. It is 4.2 GB, and is used unless you choose the
  other.
- **Gemma 4 E2B** is smaller, at 2.6 GB, and faster. Its Summaries have no parts of their own
  for decisions, tasks and open questions, and name them among the main points.

A model that is not on the phone is downloaded when you choose it, by the same rules as the
first. Until it is there, Summaries are written with the one you had. The choice is for every
Summary asked for from then on, also by a shortcut. One that is waiting or being made keeps
the model it was asked for with, and those you have stay as they are.

All models can stay on the phone. **Delete from This iPhone** removes one that is not in
use, after a question that says how much space it frees. If you go back to the first model
before the other has arrived, what has arrived of that is deleted.

### Playing

Every Recording that Tamlil holds can be played, whether its Transcription is waiting,
running, finished or ended without a Transcript, and whether or not it is saved. The player
is below the name and above the text: a button to play and pause, a slider that moves to
any point between the time played and the total length, buttons to skip 15 seconds back or
forward, and one that shows the speed and offers 0.75×, 1×, 1.25×, 1.5× and 2×. The speed applies to every Recording and is remembered.
Playing is heard with the phone on silent too, and does not disturb a Transcription. If
a Recording can't be played, the player says so, and the text can still be read. The
player is part of the page, and scrolls away with it.

One Recording plays at a time, and goes on when you leave its page. On every other page a
small bar at the bottom, above what else is there, shows its name, which opens it, a
button to pause it or play on, and one that stops it and closes the bar. On its own page
that bar is there once the player is scrolled away, so that you can pause where you are
reading, and its name leads back up to the player. The sheets for a new file, for moving
and for Tags do not have the bar. Opening another
Recording changes nothing you hear until you press play there.

Each Recording goes on from where you left it until Tamlil is closed, and then
starts from the beginning. So does one that you play again after its end.

Playing pauses when you lock the phone or switch to another app, when a call comes
in, and when headphones are unplugged. It never starts again by itself. Deleting an
Entry or dismissing a Recording stops it. Saving one does not: it plays on from its new
Entry.

#### Playing from a line

In a finished Transcript, saved or not, tap a line's
time, in blue, to play from there. With timestamps shown or hidden, touch and hold a line
and choose **Play from Here**, beside **Copy** in the menu of the selection. It plays
from the start of the line, and not from the word. If another Recording is playing,
this one takes over. With VoiceOver, **Play from Here** is among the actions of each
line.

The line being heard has a light blue wash behind its words, a blue bar at its right
edge and its time in bold, for as long as this Recording is playing or paused. In a
pause between two lines it is the one before, before anybody has spoken it is none, and
after the last words it stays the last. Where two overlap it is the one that started
later. A Match of a search keeps its own colours inside it.

While the Recording plays, the text follows: it scrolls to keep that line in view. It
does so from the start if you press play without having moved the text, when you play
from a line, and when you open the screen of a Recording that is playing. Scrolling
by hand, searching and selecting text stop this at once, and so does going back up to
the player from the small bar. From then on the text stays where you put it, also when
you pause and play again or move with the slider, and **Follow Along**, a button at the
bottom of the text, goes to the line being heard and follows again. It is there only
while the Recording is playing and the text isn't following. If the
page was open while the Recording was transcribed, the Transcript appears from its top even
if the Recording is playing, and follows only when you ask.

With VoiceOver or Switch Control the text doesn't follow by itself, so that you don't
lose your place: it does once you choose **Follow Along**, until VoiceOver is at a line
when the next one is due.

During a Transcription there is no text yet, so playing from a line waits for the Transcript.

### Folders

Tap **Add** and choose **New Folder**, on the main page or in a Folder, to make
one there. Folders can hold Folders, to any depth, and each opens a page like
the main one. **Add File** saves to the Folder that is open. Two Folders in the
same place cannot have the same name, whatever the case of its letters.

A Folder's row shows how many Recordings are in it, inner Folders included, or
**Empty**, and how many of them are running or waiting. **Needs attention** means that a
Transcription failed or was interrupted, until you try it again or delete it.

- To move an Entry or a Folder, touch and hold it and choose **Move**, open the place it
  should go to, and tap the button at the bottom, which names it, such as **Move to
  Work**. **New Folder** is there too. To move several at once, tap **Select** first. A
  Transcription that is waiting or running is not disturbed.
- To rename a Folder, touch and hold it and choose **Rename**, or open it and choose
  **Rename Folder** in the menu at the top.
- To delete a Folder, swipe its row to the left, or touch and hold it, and choose
  **Delete**. If it holds anything, you choose whether to keep that, which moves it up
  one level, or delete it too.

While something is [not saved](#sharing-a-recording-to-tamlil), the Folders on the main page
have a heading of their own.

If the list of Folders is ever lost or damaged, every Recording is on the main page. A
damaged list, or one from a later version of Tamlil, is left as it is, and Folders
cannot be made or changed while it is there. [ADR
0006](docs/adr/0006-record-folders-in-the-entry.md) describes how Folders are stored.

### Tags

A Recording is in one Folder at most, but can have any number of Tags. To put
some on, touch and hold it in the list and choose **Tags**, or tap **Add
Tags** at the top of its own screen. For a file you are adding, or a Recording that is not
started, tap **Tags** below the options. Type a name to make a Tag, or tap one you
already use to put it on or take it off. Each tap takes effect at once and does not
disturb a Transcription. To tag several Entries, tap **Select** first: a check mark
means that all of them have the Tag, and a dash that only some do. Folders cannot
be tagged.

A Tag stays until you remove it, even when nothing has it. Upper and lower case make no
difference to which Tag a name means. A new Recording starts without Tags.

Tap a Tag in the row on the main page to list the Entries that have it, from every
Folder, newest first, each with the name of its Folder. The row then offers only the
Tags that some of these have as well, and picking another leaves the Entries that
have both. Tap a picked Tag to drop it. Adding a file without them, or **Jump to Entry**, drops
all of them, and so does closing the app.

To change a Tag on every Recording that has it, saved or not, touch and hold it in the row,
or pick it and open the menu at the top:

- **Rename** gives it another name. If you already have a Tag of that name, you are
  asked whether the two should become one, with the words of both, which cannot be undone.
- **Edit Words** changes [the words that help transcribe](#words-that-help-transcribe).
- **Remove** takes it off every Recording, and deletes none of them. Its words are deleted
  with it.

If the phone runs out of space partway, some Recordings are changed and others are not,
and you are told. Doing the same again finishes it.

If the list of Tags is ever lost, the Tags that Recordings have are still there, without their
words. A damaged list, or one from a later version of Tamlil, is left as it is, and words cannot
be changed while it is there. [ADR
0009](docs/adr/0009-help-a-transcription-with-the-words-of-its-tags.md) describes how Tags are
stored.

#### Words that help transcribe

Names and terms that are seldom said often come out as common words that sound alike. A Tag can
hold such words, and Tamlil listens for them when it transcribes a Recording that has the Tag.
If a Recording has several Tags, the words of all of them help.

To make a Tag with words, type its name and tap **Advanced** beside **Create**. For a Tag you
have, choose **Edit Words** in its menu. Write one word or phrase on each line:

```
ביהולדר
אינישיאטיב
אלדריץ' בלאסט
```

Words in English letters, such as `fireball`, are written in Hebrew ones by their sound, since that
is how the speech model writes them: פיירבול. Tamlil does it by itself after you save, with the
[summary model](#summaries), and listens for up to three spellings of each. They appear under **In
Hebrew Letters** on the same page, below the word they belong to, where you can change or clear
them. What you change stays until you change the word. A word that has any Hebrew letter in it is left
alone.

Nothing shows while this is done, and no Transcription or Summary waits for it: it stops for them and
goes on afterwards. A Transcription that starts sooner is helped by the spellings there are. Without
the summary model nothing is downloaded for it, and the words are written once you have the model. If
Tamlil is closed meanwhile, it goes on when you next open it. The larger of the two summary models
spells better, and either can be wrong, so a look at the page is worth it.

You need not add forms such as הביהולדר or לביהולדר. Empty lines and repeated ones are left out.
**Import from Text File** reads a `.txt` file with one word on each line, and asks whether to add
to the words there are or replace them. You see the words before you save them.

The words count from when a Transcription starts, so a Recording that is still waiting is helped by
Tags that you put on it meanwhile. One that is running goes on undisturbed, and Transcripts you have
stay as they are. To use new words for one of those, [transcribe it again](#transcribing-again).
Transcribing with words takes longer than without.

## Use from Shortcuts

Tamlil offers Shortcuts two Actions. **Transcribe Recording** turns a Recording into its
Transcript, and **Summarize Text** turns a text into its Summary. One shortcut can do both,
by passing the text of the first on to the second.

Both run without Tamlil coming to the foreground, and without the time limit an
ordinary background Action has, because they do their work in iOS 27's long-running
mode (see [ADR 0001](docs/adr/0001-ios-27-only-long-running-intent.md)). They report how
far they have got, which that mode requires and the Lock Screen shows, also while they wait
their turn. Where nothing can be told for a while, as when a model is loaded, the bar still moves
on a very little.

They save nothing to the Library. All that Tamlil transcribes and summarizes goes through
one Line, one piece at a time: a shortcut run while the app is already working is next once
the piece in hand is done, ahead of every Recording that is waiting in the app.

### Transcribe Recording

A shortcut hands it a Recording and receives the Transcript as text, in lines like those the
app copies and shares. It has two switches, which do not follow the options chosen in the app,
and can be given a number of Speakers and Tags:

- **Include Timestamps**, on by default, begins each line with its time.
- **Detect Speakers**, off by default, labels each line with [who says it](#speakers), and begins
  a new one where the Speaker changes: `[0:03] דובר 1: שלום`, or `דובר 1: שלום` without
  timestamps. Speakers go by their numbers, and the shortcut takes several times as long. If
  only the Speakers can't be detected, it receives the text without them, and no error.
- **Number of Speakers**, empty by default, says how many there are at most, from 2 to 10, as [in
  the app](#choosing-the-number-of-speakers). Empty means **Automatic**. It is ignored while
  **Detect Speakers** is off.
- **Tags**, empty by default, picks Tags whose [words](#words-that-help-transcribe) help. A shortcut
  finds a Tag again after you rename it. If you remove it, its words help no more.

A number of Speakers that can't be chosen fails the Action before anything starts, with "The
number of speakers can be from 2 to 10, or empty for Automatic."

Stopping the shortcut stops the Transcription, and the Speaker Detection with it: no text is
returned, also when only the Speakers were missing. A Recording with no speech
in it yields empty text; one that cannot be read fails the Action with "This
recording's format isn't supported."; and a run the system ends early fails
with "Transcription was interrupted. Open Tamlil to transcribe this
recording.", even if only the Speakers were still to be detected.

### Summarize Text

A shortcut hands it any text, typed or from another step, and receives a Hebrew Summary as
plain text, as **Copy** gives it. **What It Is** can say in a few words what the text is, as
the question in the app does, and can be left empty.

Stopping the shortcut stops the Summary. Empty text fails the Action with "There is no text
to summarize." The Action never downloads the model: while that is not on the phone, it
fails with "The summary model isn't on this iPhone. Open Tamlil to download it."

## Build and run

Open `Tamlil.xcodeproj`, choose the `Tamlil` scheme and an iOS 27 simulator,
and run. Or from the command line:

```sh
xcodebuild build -project Tamlil.xcodeproj -scheme Tamlil \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

The first build downloads the sherpa-onnx 2.0.4, onnxruntime 1.28.2,
llama.cpp b10456 and whisper.cpp 1.9.2 frameworks. `TamlilKit/Package.swift` takes the first two as
the iOS release archives directly, not through the sherpa-onnx Swift package,
whose macOS archives SwiftPM refuses to extract.

The app is signed with the Increased Memory Limit entitlement, because a
summary model, or the larger speech model, takes more memory than iOS lets an app use without it.

## TestFlight

`.github/workflows/testflight.yml` puts `main` on the phone. Every hour it looks whether `main` has
moved since the last upload, and if so builds the app, signs it and uploads it. TestFlight then
offers it to the internal testing group, with no step in App Store Connect. Each uploaded commit is
tagged `testflight/<build number>`. After a build or an upload that failed there is no tag, so the
next hour tries again.

Under **What to Test**, each build lists the title of every pull request merged since the one
before, newest first. So write a title for whoever uses the app. Pull requests with the label
`internal-facing` are not named: one last line, "General bug fixes", stands for all of them.

A build stops working after 90 days. To get a new one while `main` stands still, open
[the workflow](https://github.com/itaihay/tamlil/actions/workflows/testflight.yml) and choose
**Run workflow**. GitHub turns the schedule off after 60 days without activity in the repository.
The same page then has a button that turns it back on.

Apple checks an app only when it is uploaded, and that takes the key, which pull requests can't
have. So the tests of every pull request that touches the app make the same archive without it, and
`scripts/check-testflight-archive.sh` looks for what Apple has refused before. Add to it whatever
Apple refuses next.

The key and the settings it needs are in
[docs/github-settings.md](docs/github-settings.md#testflight).

## Test

The code lives in the local Swift package `TamlilKit`, in three targets, with a
thin app on top:

| Target | Holds | Tested with |
| --- | --- | --- |
| `TamlilCore` | Everything that needs no speech engine | `swift test` on the Mac |
| `TamlilEngine` | The only code that imports sherpa-onnx and llama.cpp (iOS only) | The simulator |
| `WhisperBridge` | The little of whisper.cpp that `TamlilEngine` uses, in C | The simulator |
| `Tamlil` (app) | The screens, and the bundled models | The simulator |

```sh
# Core, on the Mac, no simulator needed
(cd TamlilKit && swift test --no-parallel)

# Engine and app, on the simulator: proves that unusable model files are
# refused, that the engine loads the models bundled into the app, that the
# reference Recording in `fixtures` is transcribed to within a word-error
# tolerance of its expected Transcript, and that the Speakers of the scripted
# conversation there are told apart, within a tolerance too. Fails unless the
# models have been fetched.
xcodebuild test -project Tamlil.xcodeproj -scheme Tamlil \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

The summary models are too large to fetch for every run, so the test that writes a Summary
with each is skipped unless `TEST_RUNNER_SUMMARY_MODELS` is set, before the second command, to
a folder that holds their files. `scripts/compare-summaries.py` leaves them in
`~/Library/Caches/tamlil-summary-models`.

The test of the larger speech model is skipped in the same way unless
`TEST_RUNNER_LARGER_SPEECH_MODEL` is set to a folder that holds its two files, which
`Tamlil/SpeechModelOption.swift` names. It takes a few minutes, because the simulator has no
GPU for it.

## Compare summary models

One command summarizes Transcripts with every model on the shortlist and writes a page
for each, with the Summaries side by side:

```sh
brew install llama.cpp
scripts/compare-summaries.py --output ~/summary-comparison transcript-1.txt transcript-2.txt
```

It downloads about 11 GB of models the first time. Keep private Transcripts and the
pages made from them out of the repository. The shortlist is at the top of the script.

## Compare voice models

One command detects the Speakers of every Recording in a folder with each candidate voice
model, and prints who speaks when, how many Speakers were found and how long it took:

```sh
brew install uv
scripts/compare-voices.py fixtures
scripts/compare-voices.py fixtures --stretch 1 3 5
```

The second also compares how long a Stretch may be, in minutes. Where a table of who speaks
when lies beside a Recording, such as `fixtures/conversation.tsv`, the share of time given
to the wrong Speaker is printed too. It downloads about 170 MB of models the first time.
Keep private Recordings, and what is printed for them, out of the repository. The
candidates and their licences are at the top of the script.
