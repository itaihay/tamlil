"""seed.py <seeds> <recordings>   (run on the runner, or here to look at what it makes)

Writes <seeds>/states, a Library with an Entry in each state of Speaker Detection, <seeds>/labelled, one
whose Entry has its Speakers, and to <recordings> the file that Add File is given.

All of it is fixtures/conversation.m4a, a made-up conversation of three made-up voices, with the words and
the times of fixtures/conversation.tsv. The times of the words within a row are spread by their letters.
Each copy of the audio ends with a few bytes of its own, for the app to take it for another Recording.

To add an Entry, add a line to STATES or LABELLED. `speakers` is what is on disk: None, waiting, done,
failed, cancelled or interrupted. One that is waiting is taken up at launch, the lowest turn first."""
import csv, datetime, hashlib, json, os, re, shutil, struct, sys, uuid

seeds, recordings = sys.argv[1:3]
here = os.path.dirname(os.path.abspath(__file__))
fixtures = os.path.join(here, "../fixtures")
now = datetime.datetime.now(datetime.timezone.utc)
epoch = datetime.datetime(2001, 1, 1, tzinfo=datetime.timezone.utc)
MINUTE, HOUR, DAY = 60, 3600, 86400

def model(variable, *where):
    """Read the ModelID that follows `variable` in the app's own source, for it to be the current one."""
    s = open(os.path.join(here, "../Tamlil/BundledModel.swift"), encoding="utf-8").read()
    found = re.search(variable + r'.*?repository: "([^"]+)",\s*commit: "([^"]+)",\s*variant: "([^"]+)"', s, re.S)
    return dict(zip(("repository", "commit", "variant"), found.groups()))
SPEECH = model(r"extension ModelID")
SEGMENTATION, EMBEDDING = model(r"segmentation: ModelID\("), model(r"embedding: ModelID\(")
TURBO = {"repository": "ivrit-ai/whisper-large-v3-turbo-ggml",
         "commit": "2130c78e4a9cb4914cc4df91a1c3031407789705", "variant": "f16"}
def file_name(m): return "@".join(m.values()).replace("/", "--")

with open(f"{fixtures}/conversation.tsv", encoding="utf-8") as f:
    ROWS = [(float(r["start"]), float(r["end"]), int(r["speaker"]), r["words"])
            for r in csv.DictReader(f, delimiter="\t")]
AUDIO = open(f"{fixtures}/conversation.m4a", "rb").read()
LENGTH = 133.5
# Two rows were said over others, and no words of theirs are recognized.
UNHEARD = {13, 16}
# These rows follow each other so fast that they are one Segment, which is split where the Speaker changes.
TOGETHER = [(3, 6), (7, 10), (18, 19), (23, 24)]

def words_of(row):
    start, end, _, text = ROWS[row]
    words, done = [], 0
    for word in text.split():
        words.append((round(start + (end - start) * done / len(text) * 0.97, 2), word))
        done += len(word) + 1
    return words

def segment(words, end):
    texts = [w if n == 0 else " " + w for n, (_, w) in enumerate(words)]
    return {"start": words[0][0], "end": round(end, 2), "text": "".join(texts),
            "words": [{"start": s, "text": t} for (s, _), t in zip(words, texts)]}

def segments(first):
    """The Transcript from the row `first` on: rows that go together as one Segment, and long ones as one
    for every two sentences."""
    found, row = [], first
    while row < len(ROWS):
        if row in UNHEARD: row += 1; continue
        last = next((b for a, b in TOGETHER if a == row), None)
        if last:
            found.append(segment([w for r in range(row, last + 1) for w in words_of(r)], ROWS[last][1]))
            row = last + 1; continue
        part, sentences = [], 0
        words = words_of(row)
        for n, word in enumerate(words):
            part.append(word)
            sentences += word[1][-1] in ".?"
            if n == len(words) - 1: found.append(segment(part, ROWS[row][1]))
            elif sentences == 2 and len(words) - n > 6:
                found.append(segment(part, words[n + 1][0] - 0.2)); part, sentences = [], 0
        row += 1
    return found

TURNS = [{"start": s, "end": e, "voice": v - 1} for s, e, v, _ in ROWS]

def opening(spoken):
    line = ""
    for word in " ".join(s["text"] for s in spoken).split():
        if len(line) + 1 + len(word) > 120: break
        line = f"{line} {word}".strip()
    return line

copies = 0
def write(directory, name, ago, speakers, first, turn=None, tags=None, unsaved=False, both=False):
    global copies
    copies += 1
    directory = f"{directory}/{str(uuid.uuid4()).upper()}"
    os.makedirs(f"{directory}/Transcripts")
    audio = AUDIO + struct.pack(">I4sI", 12, b"free", copies)
    open(f"{directory}/audio.m4a", "wb").write(audio)
    spoken = segments(first)
    details = {"formatVersion": 2 if unsaved else 6, "name": name, "state": "finished",
               "dateAdded": (now - datetime.timedelta(seconds=ago) - epoch).total_seconds(),
               "audioDigest": hashlib.sha256(audio).hexdigest(), "audioFile": "audio.m4a",
               "includesTimestamps": True, "includesSpeakers": True, "detectsSpeakers": speakers is not None,
               "length": LENGTH, "openingLine": opening(spoken)}
    if speakers: details["speakers"] = speakers
    if turn: details["turn"] = turn
    if both: details["shownModel"] = TURBO
    if unsaved: details["isUnreadable"] = False
    else: details["tags"] = tags or []
    json.dump(details, open(f"{directory}/details.json", "w"), ensure_ascii=False)
    json.dump({"formatVersion": 2, "model": SPEECH, "segments": spoken},
              open(f"{directory}/Transcripts/{file_name(SPEECH)}.json", "w"), ensure_ascii=False)
    if both:
        json.dump({"formatVersion": 2, "model": TURBO, "segments": spoken, "timeTaken": 41},
                  open(f"{directory}/Transcripts/{file_name(TURBO)}.json", "w"), ensure_ascii=False)
    for speech in ([SPEECH, TURBO] if both else [SPEECH]) if speakers == "done" else []:
        place = f"{directory}/Labellings/{file_name(speech)}/{file_name(SEGMENTATION)}"
        os.makedirs(place)
        json.dump({"formatVersion": 3, "transcriptModel": speech, "segmentationModel": SEGMENTATION,
                   "embeddingModel": EMBEDDING, "turns": TURNS, "names": {}, "merges": []},
                  open(f"{place}/{file_name(EMBEDDING)}.json", "w"), ensure_ascii=False)

# name, seconds ago, speakers, the row it begins with, turn, tags. The test has these names too.
STATES = [
  ("טיול לירושלים", 4 * MINUTE, "waiting", 0, 1, []),          # soon held at 43%
  ("מה מביאים לטיול", 9 * MINUTE, "waiting", 14, 2, []),       # waits behind it
  ("שיחה על המסלול", 2 * HOUR, "failed", 2, None, []),
  ("Weekend plans", DAY, None, 1, None, ["טיולים"]),
]
LABELLED = [
  ("תכנון הטיול", 40 * MINUTE, "done", 0, None, ["טיולים"]),
  ("Weekend plans", DAY, None, 1, None, []),
]
BOTH = ("בשני מודלים", 3 * HOUR, "done", 0)
BOTH_CANCELLED = ("בלי דוברים", 5 * HOUR, "failed", 0)
UNSAVED = ("שיחה ששותפה", 12 * MINUTE, "done", 0)

shutil.rmtree(seeds, ignore_errors=True)
os.makedirs(recordings, exist_ok=True)
for seed, entries in (("states", STATES), ("labelled", LABELLED)):
    for name, ago, speakers, first, turn, tags in entries:
        write(f"{seeds}/{seed}/Library/Entries", name, ago, speakers, first, turn, tags)
for entry in (BOTH, BOTH_CANCELLED): write(f"{seeds}/labelled/Library/Entries", *entry, both=True)
write(f"{seeds}/labelled/Unsaved/Recordings", *UNSAVED, unsaved=True)
shutil.copy(f"{fixtures}/conversation.m4a", f"{recordings}/שיחה בין שלושה.m4a")
print("seeded", {k: len(os.listdir(f"{seeds}/{k}/Library/Entries")) for k in os.listdir(seeds)})
