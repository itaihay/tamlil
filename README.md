# Tamlil

Tamlil (תמליל) turns audio recordings into Hebrew text on the phone itself.
The vocabulary is defined in [GLOSSARY.md](GLOSSARY.md) and the decisions in
[docs/adr](docs/adr).

## Requirements

- Xcode 27 with the iOS 27 simulator runtime. The app targets iOS 27 only.

## Fetch the speech model

The app bundles the ivrit-ai `zipformer2-66m-streaming-he` model (int8
sherpa-onnx export, about 72 MB, CC-BY-4.0). The model files are not in git,
so fetch them once after cloning:

```sh
./scripts/fetch-model.sh
```

This downloads four files from a pinned Hugging Face commit into
`Tamlil/Model` and checks each against its SHA-256. A file that does not match
is discarded and the script exits with an error. Running it again skips the
files that are already in place.

An app built without the model files still launches and shows what is saved,
with "The speech model couldn't be loaded." above it.

## Use

The main page is the Library: the Recordings you added or saved, each with its
Transcript. Your [Folders](#folders) come first, by name, and below them the
Recordings that are in none, newest first. Once you use [Tags](#tags), they are
in a row above both. While the Library is empty, the page says instead what Tamlil
does and the three ways to bring a Recording in: a file, the share sheet of
another app, and Shortcuts. **Add File** is then the large button at the bottom,
and **New Folder** is in the menu at the top.

Tap **Add** (the plus at the bottom), choose **Add File**, and pick an m4a, mp3
or wav Recording from Files. A sheet over the Library shows its name, length and
size, the Folder it will be saved in, how many Recordings are ahead of it, if any
are, and the option for its Transcription:

- **Timestamps** chooses whether each line of the Transcript starts with its time.

The options start out as you chose them last, with timestamps on the first
time. **Transcribe** saves the Recording and starts, and **Cancel**, or swiping the
sheet down, saves nothing. Tamlil keeps its own copy, so the original can be
moved or deleted.

Each Recording has one Entry in the list, named after its file until you rename
it, and shows when it was added, how long the Recording is, and its Tags. Once
its Transcription is finished it also shows the first words of the Transcript,
if there was any speech, and has no other mark. Any other says at its end that
it is waiting, running, failed, cancelled or interrupted, and the running one
stands out in a violet band, with a percentage and a line along its foot that
grows. Entries are transcribed one at a time in the order they were added,
whatever Folder they are in, and more can be added meanwhile.

Tap an Entry to open it:

- A finished one is a page to read: its name, when it was added, how long it is,
  its Folder and its Tags, and below them its Transcript, set in Frank Ruhl
  Libre. Each Segment is a paragraph with the time at which it starts beside it,
  such as `0:03`, or `1:02:45` past an hour. A Segment ends wherever the engine
  detects a pause, and after 20 seconds of speech without one. In the bar at the
  bottom, **Text Options** (the letters) shows or hides the timestamps, for this
  Entry alone, and sets the **Text Size** of every Transcript, on top of the
  phone's own. Touch and hold a Segment to select part of it and copy that as plain
  text. Playing can start [from any of them](#playing-from-a-line). **Copy** puts the text on the clipboard, and **Share** hands it to
  the system share sheet, with one Segment per line. With timestamps shown, each
  line starts with its time in brackets, such as `[0:03]`. A Recording with no
  speech in it shows "No speech found".
- A running one has the same page. Below its name a percentage and a bar show how
  far it is, and below them its text appears as it is recognized. Finished Segments
  stay as they are, and the line still being spoken, shown dimmed, grows and may
  change until its Segment ends. The page follows new text until you scroll back,
  and follows again once you return to the end. The percentage is then also under
  the name at the top of the screen. The finished Transcript takes the place of the
  live text where you are reading.
- A waiting one says that it is waiting its turn. It and a running one offer
  **Cancel Transcription** in the bar at the bottom, which discards whatever was
  recognized so far.
- One that failed, was cancelled or was interrupted says what happened, and that the
  Recording is safe. **Try Again** uses the saved audio and goes ahead of the Entries
  that are waiting.

To find an Entry, type in the search field at the bottom. It looks through the
names of all Entries in the Folder that is open and in its inner Folders, or in
the whole Library on the main page, and the Transcripts of the finished ones as
you type. It lists what it finds newest first, with the name of each one's
Folder if they are in several. An Entry whose Transcript has the words shows the
first line where they were said, with its time beside it, and the number of
Matches. Tap it to open the Transcript at that line with the search already on.
An Entry found only by its name opens at the top as usual, and going back
returns to the results. With [Tags](#tags) picked, only the Entries that have
them are searched. The names of Tags are not.

To search one Transcript, also one of a shared Recording that is not saved, tap
the magnifying glass above it. The search opens at the bottom, in place of the
bar with **Copy** and **Share**, and stays above the keyboard while you type. Every
Match is marked in light violet and the current one in solid violet, with a count
such as "2 of 7" and arrows to the previous and the next, which go around at either
end. The cross closes the search and brings the bar back, with **Save to Library** if the
Recording is a shared one. While the Recording plays, the line being heard is marked in
blue, and the text stays with the search. There is no search in text that is still being recognized.

Both searches follow the same rules:

- Letters are found anywhere in a word, so "שלום" finds "השלום", and also
  "תשלום".
- Several words are found only as one phrase, in the order typed, even if a pause
  split it across lines.
- Punctuation, vowel points and upper or lower case make no difference, a hyphen
  is the same as a space, and a final letter is the same as its ordinary form.
- Only what was said is searched, and not the timestamps.

To rename an Entry, touch and hold it in the list, or tap its name at the top
of its own screen, and choose **Rename**. The menu at the top of a Transcript
has it too. This works at any time, and does not
disturb a Transcription that is waiting or running. Two Entries may have the
same name.

To delete an Entry, swipe its row to the left, or touch and hold it, and choose
**Delete**. Once you confirm, its audio and Transcripts are removed for good. If
it was waiting or being transcribed, its Transcription is cancelled and the next
one starts. The original file is not touched, and can be added again as new.

To do something with several at once, tap **Select**, then the Entries and Folders
you want or **Select All**, and choose **Move**, **Tags** or **Delete** at the bottom.
**Delete** asks once for everything, and says how many Recordings will be gone for
good. If a Folder among them holds anything, you choose whether to keep that.

Transcriptions carry on when you switch to another app or lock the phone, until
every Entry has had its turn. The system shows their progress meanwhile, with a
way to cancel. It may also end them early, for instance when resources run
short, and does not tell Tamlil which of the two happened. Either way the Entry
being transcribed is marked as interrupted, and those waiting continue when you
open Tamlil again. If the system declines to run Tamlil in the background at
all, Transcriptions run while the app is open. Closing Tamlil in the app
switcher stops them.

A file whose audio is already in the Library is not saved again, whatever its
name: instead of the options, the sheet offers **Jump to Entry**, which opens the
Folder it is in and shows where it is. One that cannot be read as audio is refused with "This
recording's format isn't supported."

The Library is still there after the app is closed, and is part of the
phone's backup. Entries that were waiting continue at the next launch. One
that was being transcribed is marked as interrupted and left until you try it
again, so that a file which crashes the app cannot do so at every launch.
[ADR 0004](docs/adr/0004-keep-each-entry-in-a-folder.md) describes how it is
stored.

After an update from a version that did not show them, the lengths and first words of
the Recordings you already have appear by themselves shortly after Tamlil is opened.
Nothing is transcribed again.

A Recording can also be shared to Tamlil from another app, such as Voice Memos,
Files or Mail: choose Tamlil in the share sheet, and the app opens and starts
the Transcription at once, with the options you chose last for a file. It opens
above the Library on the same page as an Entry, called **Shared Recording**, with
the same progress, live text and **Cancel Transcription**, which closes it. Below its
name are its length and, in violet, **Not saved**. If you were
choosing the options for a file, naming, moving or deleting an Entry or a Folder,
or renaming or removing a Tag, that is closed and nothing changes. The list of Tags
is closed too, and what you had already tapped there stays.

A shared Recording is not saved by itself (see [ADR
0003](docs/adr/0003-save-only-what-the-person-keeps.md)). Once it is
transcribed, **Save to Library**, the blue button beside **Copy**, **Share** and
**Text Options** at the bottom, adds an Entry to
the main page with its audio and its Transcript, with timestamps shown or hidden
as they are on the screen, and without transcribing it again. The button then
says **Saved to Library**, and "Not saved" is gone. A Recording with no
speech in it can be saved too. If the Library already holds the same audio, nothing is added, and the button is
**Jump to Entry** instead, which closes the screen and shows where it is. If you
save nothing, the Transcript is gone once you tap **Done**, and so is the copy
of the audio that Tamlil works on. A copy left behind because the app was closed
is deleted the next time it starts.

A Recording shared while any other is waiting or being transcribed, whether in
the Library, on the screen or by a shortcut, is refused with a message, and the
others carry on. A shared Recording too is transcribed while you are in another
app, and if that is ended early the screen shows "Transcription was interrupted.
Open Tamlil to transcribe this recording."

What could not be done is said in a notice at the top of the screen, which stays
until you dismiss it. While the speech model is loading, or if it could not be
loaded, a notice in the Library says so.

**About**, in the menu at the top of the Library and of every Folder, credits the
speech model and links to its page, as the model's CC-BY-4.0 licence requires, and
says whether it is loaded. It also credits Frank Ruhl Libre, the typeface of the
Transcripts, which the app carries under the SIL Open Font License.

### Summaries

This is not in the app from TestFlight yet, only in a debug build, where a stand-in writes
the same made-up text for every Recording. The model that will write them is still to be
chosen.

A finished Transcript with speech in it can be summarized in Hebrew: tap **Summary**, in
the bar beside **Copy** and **Share**. Tamlil asks first, and you can say in a few words what
the Recording was, which helps it to get names and terms right. A percentage and a
bar show how far it is, and the Summary appears as it is written. **Cancel Summary** stops
it.

You can close the sheet meanwhile, or leave the app: a Summary waits its turn and is made
in the background as a Transcription is, and its Entry says so in the list. One that is
cut off by closing Tamlil is not taken up again. From then on **Summary** shows what was
saved, to read, **Copy** or **Share**. **Summarize Again**, at the top of it, asks once more
and replaces the Summary when the new one is ready.

The search looks through Summaries too. An Entry whose Transcript does not have the
words but whose Summary does shows that line as **From the summary**, and opens on it.

A shared Recording can be summarized before it is saved. **Save to Library** keeps the
Summary with it, also one that is still being made, and closing it without saving loses
both.

The model that writes them is not part of the app
([ADR 0007](docs/adr/0007-download-the-summary-model.md)). It is downloaded
once, by itself when Tamlil is first open on Wi-Fi. On cellular Tamlil says how large it is
and waits for a yes or for Wi-Fi. Keep the app open meanwhile. If the download is cut off,
it goes on from there the next time. Until the model is there, **Summary** shows how far the
download is, or offers to start it or try again. After that no internet is needed.

### Playing

Every Recording that Tamlil holds can be played, whether its Transcription is
waiting, running, finished or ended without a Transcript, and a shared one for as
long as it is on the screen. The player is below the name and above the text: a button
to play and pause, a slider that moves to any point between the time played and the
total length, buttons to skip 15 seconds back or forward, and one that shows the speed and offers 0.75×, 1×, 1.25×, 1.5× and 2×.
The speed applies to every Recording and is remembered. Playing is heard with the
phone on silent too, and does not disturb a Transcription. If a Recording can't be
played, the player says so, and the text can still be read. The player is part of the
page, and scrolls away with it.

One Recording plays at a time, and goes on when you leave its screen. On every
other screen a small bar at the bottom, above what else is there, shows its name, which
opens it, a button to pause it or play on, and one that stops it and closes the bar. On
its own screen that bar is there once the player is scrolled away, and its name leads
back up to the player. Opening another
Recording changes nothing you hear until you press play there. If a shared
Recording is on the screen and its text is not saved, tapping the name asks before
closing it.

Each Recording goes on from where you left it until Tamlil is closed, and then
starts from the beginning. So does one that you play again after its end.

Playing pauses when you lock the phone or switch to another app, when a call comes
in, and when headphones are unplugged. It never starts again by itself. Deleting an
Entry stops it. Closing a shared Recording stops it too, unless you saved it: then
it plays on from its new Entry.

#### Playing from a line

In a finished Transcript, of an Entry or of a shared Recording, tap a line's
timestamp to play from there. With timestamps shown or hidden, touch and hold a line
and choose **Play from Here**, beside **Copy** in the menu of the selection. It plays
from the start of the line, and not from the word. If another Recording is playing,
this one takes over. With VoiceOver, **Play from Here** is among the actions of each
line.

The line being heard has a light blue wash behind its words and its time in bold blue,
for as long as this Recording is playing or paused. If **Differentiate Without Color**
is on in the phone's settings, there is a bar at its right edge too. In a pause between
two lines it is the one before, before anybody has spoken it is none, and after the last
words it stays the last. Where two overlap it is the one that started later. A Match of
a search keeps its own colours inside it.

While the Recording plays, the text follows: it scrolls to keep that line in view. It
does so from the start if you press play without having moved the text, when you play
from a line, and when you open the screen of a Recording that is playing. Scrolling
by hand, searching and selecting text stop this at once, and so does going back up to
the player from the small bar. From then on the text stays where you put it, also when
you pause and play again or move with the slider, and **Follow Along**, a button at the
bottom of the text, goes to the line being heard and follows again. It is there only
while the Recording is playing and the text isn't following. If you were reading the
text while it was being recognized, the finished Transcript opens where you were, and
follows only when you ask.

With VoiceOver or Switch Control the text doesn't follow by itself, so that you don't
lose your place: it does once you choose **Follow Along**, until VoiceOver is at a line
when the next one is due.

During a Transcription nothing is marked. Its text follows the newest words as
always, and playing from a line waits for the Transcript.

### Folders

Tap **Add** and choose **New Folder**, on the main page or in a Folder, to make
one there. Folders can hold Folders, to any depth, and each opens a page like
the main one. **Add File** saves to the Folder that is open. Two Folders in the
same place cannot have the same name, whatever the case of its letters.

A Folder's row shows how many Recordings are in it, inner Folders included, and how
many of them are running or waiting. **Needs attention** means that a Transcription
failed or was interrupted, until you try it again or delete it.

- To move an Entry or a Folder, touch and hold it and choose **Move**, open the
  place it should go to, and tap the button at the bottom, which names it, such as
  **Move to Work**. **New Folder** is there too. To move several at once, tap
  **Select** first. A Transcription that is waiting or
  running is not disturbed.
- To rename a Folder, touch and hold it and choose **Rename**.
- To delete a Folder, swipe its row to the left, or touch and hold it, and
  choose **Delete**. If it holds anything, you choose whether to keep that, which
  moves it up one level, or delete it too.

If the list of Folders is ever lost or damaged, every Recording is on the main
page. A damaged list, or one from a later version of Tamlil, is left as it is,
and Folders cannot be made or changed while it is there.
[ADR 0006](docs/adr/0006-record-folders-in-the-entry.md) describes how Folders
are stored.

### Tags

A Recording is in one Folder at most, but can have any number of Tags. To put
some on, touch and hold its Entry in the list and choose **Tags**, or tap **Add
Tags** at the top of its own screen. Type a name to make a Tag, or tap one you
already use to put it on or take it off. Each tap takes effect at once and does not
disturb a Transcription. To tag several Entries, tap **Select** first: a check mark
means that all of them have the Tag, and a dash that only some do. Folders cannot
be tagged.

A Tag comes into being when you first put it on an Entry, and is gone when no Entry
has it. Upper and lower case make no difference to which Tag a name means. A new
Recording starts without Tags.

Tap a Tag in the row on the main page to list the Entries that have it, from every
Folder, newest first, each with the name of its Folder. The row then offers only the
Tags that some of these have as well, and picking another leaves the Entries that
have both. Tap a picked Tag to drop it. Adding a file, or **Jump to Entry**, drops
all of them, and so does closing the app.

To change a Tag on every Entry that has it, touch and hold it in the row:

- **Rename** gives it another name. If you already have a Tag of that name, you are
  asked whether the two should become one, which cannot be undone.
- **Remove** takes it off every Entry, and deletes none of them.

If the phone runs out of space partway, some Entries are changed and others are not,
and you are told. Doing the same again finishes it.

## Use from Shortcuts

Tamlil offers Shortcuts two Actions. With **Transcribe Recording**, a shortcut
hands it a Recording and receives the Transcript as text. **Include
Timestamps**, on by default, chooses between the timestamped lines the screen
shows and the same lines without the prefix. It does not follow the options
chosen in the app.

The Action runs without Tamlil coming to the foreground, and without the
time limit an ordinary background Action has, because it does its work in
iOS 27's long-running mode (see
[ADR 0001](docs/adr/0001-ios-27-only-long-running-intent.md)). It reports how
far it has got throughout, which that mode requires and the Lock Screen
shows.

Stopping the shortcut cancels the Transcription. A Recording with no speech
in it yields empty text; one that cannot be read fails the Action with "This
recording's format isn't supported."; and a run the system ends early fails
with "Transcription was interrupted. Open Tamlil to transcribe this
recording."

The Action saves nothing to the Library. Both are transcribed through the one
Line, so their Transcriptions never run at the same time: a shortcut run while
the app is already transcribing is next once that is done, and an Entry waits
for a shortcut's in the same way.

With **Summarize Text**, a shortcut hands Tamlil any text, such as what
**Transcribe Recording** returned, and receives its Summary as text. **What It Is**, which
can be left empty, is what the app asks for before it summarizes. It runs in the same way,
waits in the same Line and saves nothing either. It fails if there is no text, and if the
summary model is not on the phone, which it does not download: open Tamlil for that.

## Build and run

Open `Tamlil.xcodeproj`, choose the `Tamlil` scheme and an iOS 27 simulator,
and run. Or from the command line:

```sh
xcodebuild build -project Tamlil.xcodeproj -scheme Tamlil \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

The first build downloads the sherpa-onnx 2.0.4 and onnxruntime 1.28.2
frameworks. `TamlilKit/Package.swift` takes them as the iOS release archives
directly, not through the sherpa-onnx Swift package, whose macOS archives
SwiftPM refuses to extract.

## Test

The code lives in the local Swift package `TamlilKit`, in two targets, with a
thin app on top:

| Target | Holds | Tested with |
| --- | --- | --- |
| `TamlilCore` | Everything that needs no speech engine | `swift test` on the Mac |
| `TamlilEngine` | The only code that imports sherpa-onnx (iOS only) | The simulator |
| `Tamlil` (app) | The screens, and the bundled model | The simulator |

```sh
# Core, on the Mac, no simulator needed
(cd TamlilKit && swift test --no-parallel)

# Engine and app, on the simulator: proves that unusable model files are
# refused, that the engine loads the model bundled into the app, and that the
# reference Recording in `fixtures` is transcribed to within a word-error
# tolerance of its expected Transcript. Fails unless the model has been
# fetched.
xcodebuild test -project Tamlil.xcodeproj -scheme Tamlil \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```
