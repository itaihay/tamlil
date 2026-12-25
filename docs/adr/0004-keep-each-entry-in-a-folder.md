# Keep each Library Entry in a folder of plain files

Each **Entry** of the **Library** is a folder in the app's Application Support directory, holding the audio, a JSON file of details, and one JSON file per **Transcript**. The audio has to be a file anyway, so keeping everything else beside it means the two cannot fall out of step, and deleting an Entry is deleting its folder.

## Considered Options

- **SwiftData for the records, with the audio in files.** Rejected: it brings queries the Library has no use for while it has no search, and leaves two stores to keep in agreement whenever an Entry is added, deleted or cut short.

## Consequences

- Listing the Library reads the details of every Entry. If it grows large enough for that to be slow, or gains search, an index can be built from the folders, which stay the source of truth.
- Nothing migrates the files for us, so later versions must be able to read what earlier ones wrote.
- An Entry must never be seen half-written: its folder is put together elsewhere and moved into place, and its JSON files are replaced whole. Nor half-deleted: its folder is moved out the same way before it is removed.
- The details hold a SHA-256 of the audio, which is how a file added twice is recognized, whatever its name.
- A Transcript is stored with its model's repository, commit and variant. A new version of a model can write different text, so it counts as another model.
- The Library, audio included, is part of the phone's backup, since an Entry is kept until the person deletes it.
