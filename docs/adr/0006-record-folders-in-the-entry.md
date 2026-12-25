# Record an Entry's Folder in its details, not by where it is stored

A **Folder** is not a directory on disk. Each **Entry** stays in the place ADR 0004 gives it, directly under `Entries` and named by its id, and its details name the Folder it is in. The Folders themselves, each with an id, a name and the Folder it is in, are listed in one JSON file beside `Entries`. Moving an Entry then rewrites one small file and never touches its audio, even while it is being transcribed.

## Considered Options

- **Make each Folder a real directory, with its Entries inside.** Rejected: moving a Folder would change the path of audio that is being read, names would have to be made safe for the file system, and finding an Entry would mean searching a tree.
- **List in the Folders file which Entries each one holds.** Rejected: an Entry could be listed twice or not at all, and deleting one would mean changing two places that can fall out of step.

## Consequences

- An Entry whose Folder is missing is shown on the main page, so a lost or damaged Folders file costs the sorting and never a **Recording**. A file that cannot be read is left as it is, not overwritten.
- Deleting a Folder writes to several files. Its contents are moved or deleted first and the Folder last, so one cut short leaves a Folder that can be deleted again.
- Entries saved before Folders existed name none, and so start out on the main page.
