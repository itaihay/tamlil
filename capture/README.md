# Screenshot walkthrough of Speaker Detection (temporary)

This branch never merges. A push runs `.github/workflows/capture.yml` on GitHub's Mac: three jobs (light,
dark, largest text), each of which patches the app (`patch.py`), seeds a Library (`seed.py`), and walks
through the screens (`UITests/Capture.swift`). Each takes about 20 minutes.

- Rerun: `git commit --allow-empty -m "Capture again" && git push`.
- Results: `capture/get.sh [run id]` prints the CHECK lines and puts the images in `/home/user/shots`.
- New app code: rebase or merge it into this branch. If `patch.py` stops with "0 times", the line it goes
  by has changed.
- New screen: write a function in `Walk`, call it in a `step` of one of the tests, and take its picture
  with `shoot("name")`. A step that fails leaves the next as it was.
- Another state to begin with: a line in `STATES` or `LABELLED` of `seed.py`.
- Rerun only some tests: name them in `capture/only.txt`, a line for each part, such as
  `light test4Samples test3Naming`. Delete the file for all of them. `get.sh` leaves the other images alone.
