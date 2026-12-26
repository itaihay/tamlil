"""seed.py <reference.wav, 16 kHz mono> <seeds> <recordings>

Writes the Libraries <seeds>/calm, /busy and /folder, and the files the test picks and shares to
<recordings>. All audio is the reference Recording over and over, begun at one of its sentences, and a
Transcript is fixtures/reference.txt at the times those sentences are really said.

They are in format 4 of details.json, from before lengths and opening lines were kept, which the app has
to find out (#116). An Entry that is "waiting" is taken up at launch: the one with the lowest turn is
soon running. One that is "transcribing" would be shown as interrupted."""
import array, datetime, hashlib, json, os, shutil, subprocess, sys, uuid, wave

reference, seeds, recordings = sys.argv[1:4]
now = datetime.datetime.now(datetime.timezone.utc)
epoch = datetime.datetime(2001, 1, 1, tzinfo=datetime.timezone.utc)
MODEL = {"repository": "ivrit-ai/zipformer2-66m-streaming-he",
         "commit": "ee769a2a13b887f91572eec349458bfb0fe79e7a", "variant": "int8"}
TRANSCRIPT = "@".join(MODEL.values()).replace("/", "--") + ".json"
RATE = 16000
MINUTE, HOUR, DAY = 60, 3600, 86400

with wave.open(reference) as r:
    assert (r.getnchannels(), r.getsampwidth(), r.getframerate()) == (1, 2, RATE)
    samples = array.array("h", r.readframes(r.getnframes()))
PERIOD = len(samples) / RATE
assert 31 < PERIOD < 31.4, PERIOD
# When each sentence begins and ends, found with ffmpeg's silencedetect.
TIMES = [(1.7, 5.6), (6.0, 10.8), (11.3, 18.4), (19.3, 25.8), (26.0, 29.7)]
words = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../fixtures/reference.txt"),
             encoding="utf-8").read().strip()
SENTENCES = [s.strip().rstrip(".") + "." for s in words.split(". ")]
assert len(SENTENCES) == len(TIMES), SENTENCES

def audio(path, seconds, first, mark, silent=False):
    """Write `seconds` of speech from sentence `first` on. `mark` makes it differ from any other."""
    count = int(seconds * RATE)
    if silent:
        data = array.array("h", bytes(2 * count))
    else:
        begin = int((TIMES[first][0] - 0.3) * RATE)
        turned = samples[begin:] + samples[:begin]
        data = (turned * (count // len(turned) + 1))[:count]
    data[0] = mark
    with wave.open(path, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(RATE); w.writeframes(data.tobytes())

def segments(seconds, first):
    """What is said in that audio, a Segment for each sentence that is not cut off."""
    begin, found, n = TIMES[first][0] - 0.3, [], first
    while True:
        lap, k = divmod(n, len(TIMES))
        start, end = (t + lap * PERIOD - begin for t in TIMES[k])
        if end > seconds: return found
        found.append({"start": round(start, 2), "end": round(end, 2), "text": SENTENCES[k]})
        n += 1

LECTURES, WORK, PERSONAL, ARCHIVE, TERM = "Lectures", "Work", "אישי", "Archive", "סמסטר א׳"
FOLDERS = {n: str(uuid.uuid4()).upper() for n in (LECTURES, WORK, PERSONAL, ARCHIVE, TERM)}
PARENT = {TERM: LECTURES}

# name, state, seconds ago, seconds long, folder, tags, the sentence it begins with
COMMON = [
  ("ישיבת צוות – תקציב", "finished", 25 * MINUTE, 42 * MINUTE + 5, None, ["Budget", "Client A"], 0),
  ("פגישה בשבת", "finished", 95 * MINUTE, 3 * MINUTE + 7, None, [], 2),
  ("שיחה עם רופא", "interrupted", DAY, 12 * MINUTE, None, ["Client A"], 1),
  ("Phone call", "cancelled", 3 * DAY, 200, None, [], 1),
  ("Test recording", "finished", 4 * DAY, 8, None, [], None),
  ("Interview", "finished", 5 * DAY, 58 * MINUTE, None, ["תקציב"], 3),
  ("פודקאסט Episode 12 – ראיון עם Dana על data", "finished", 12 * DAY, 88 * MINUTE, None,
   ["Budget", "ראיונות", "Follow up"], 4),
  ("Old memo", "failed", 400 * DAY, 40, None, [], 1),
  ("Lecture 1 – Introduction", "finished", 30 * DAY, 80 * MINUTE, LECTURES, ["Course"], 0),
  ("Lecture 2 – Probability", "finished", 23 * DAY, 85 * MINUTE, LECTURES, ["Course"], 3),
  ("הרצאה 3 – הסתברות מותנית", "finished", 16 * DAY, 78 * MINUTE, TERM, ["Course"], 1),
  ("Standup", "finished", 2 * DAY, 11 * MINUTE, WORK, ["Client A"], 2),
  ("Client call", "finished", 6 * DAY, 34 * MINUTE, WORK, ["Client A", "Follow up"], 4),
  ("הודעה מאמא", "failed", 7 * DAY, 95, PERSONAL, [], 1),
]
LONG = ("Lecture 4 – Statistics", 12 * MINUTE, 170 * MINUTE, ["Course"], 0)
MEMO = ("Voice memo 14", 8 * MINUTE, 3 * MINUTE, [], 3)
LAST = ("סיכום שבועי", 5 * MINUTE, 9 * MINUTE, ["Client A"], 1)
def waiting(what, folder, turn): return (what[0], "waiting", what[1], what[2], folder, what[3], what[4], turn)
LIBRARIES = {
  "calm": COMMON,
  "busy": COMMON + [waiting(LONG, None, 1), waiting(MEMO, None, 2), waiting(LAST, WORK, 3)],
  "folder": COMMON + [waiting(LONG, LECTURES, 1), waiting(LAST, WORK, 2), waiting(MEMO, None, 3)],
}

shutil.rmtree(seeds, ignore_errors=True)
os.makedirs(seeds); os.makedirs(recordings, exist_ok=True)
made = {}   # name -> (path, digest), each written once and linked to from every Library
for library, entries in LIBRARIES.items():
    root = f"{seeds}/{library}"
    for name, state, ago, seconds, folder, tags, first, *turn in entries:
        directory = f"{root}/Entries/{str(uuid.uuid4()).upper()}"; os.makedirs(directory + "/Transcripts")
        path = f"{directory}/audio.wav"
        if name in made: os.link(made[name][0], path)
        else:
            audio(path, seconds, first or 0, len(made) + 1, silent=first is None)
            made[name] = (path, hashlib.sha256(open(path, "rb").read()).hexdigest())
        added = now - datetime.timedelta(seconds=ago)
        details = {"formatVersion": 4, "name": name, "dateAdded": (added - epoch).total_seconds(),
          "audioDigest": made[name][1], "audioFile": "audio.wav", "state": state,
          "includesTimestamps": True, "tags": tags}
        if folder: details["folder"] = FOLDERS[folder]
        if turn: details["turn"] = turn[0]
        json.dump(details, open(directory + "/details.json", "w"), ensure_ascii=False)
        if state == "finished":
            spoken = [] if first is None else segments(seconds, first)
            json.dump({"formatVersion": 2, "model": MODEL, "segments": spoken},
                      open(f"{directory}/Transcripts/{TRANSCRIPT}", "w"), ensure_ascii=False)
    json.dump({"formatVersion": 1, "folders": [
        {"id": id, "name": n, **({"parent": FOLDERS[PARENT[n]]} if n in PARENT else {})}
        for n, id in FOLDERS.items()]}, open(f"{root}/Folders.json", "w"), ensure_ascii=False)

# What is picked and shared. The names are what the sheet and the page show.
FILES = [("Board meeting", 42 * MINUTE, 0), ("Follow me", 4 * MINUTE, 1), ("Long talk", 64 * MINUTE, 2),
         ("הקלטה חדשה 7", 65, 3), ("Quiet room", 6, None)]
for n, (name, seconds, first) in enumerate(FILES):
    audio(f"{recordings}/{name}.wav", seconds, first or 0, 100 + n, silent=first is None)
os.makedirs(f"{recordings}/small", exist_ok=True)
for n in range(1, 11):
    where = "small/" if n <= 5 else ""
    audio(f"{recordings}/{where}Tiny {n}.wav", 0.4, 0, 200 + n, silent=True)
shutil.copy(made["Interview"][0], f"{recordings}/Interview copy.wav")
open(f"{recordings}/Broken.wav", "w").write("This is no audio.")
if shutil.which("afconvert"):   # an m4a, as Voice Memos makes them
    made_it = any(subprocess.run(
        ["afconvert", "-f", "m4af", *how, f"{recordings}/Board meeting.wav",
         f"{recordings}/Board meeting.m4a"]).returncode == 0
        for how in (["-d", "aac@44100", "-b", "64000"], ["-d", "aac"]))
    assert made_it, "no m4a"
print("seeded", {k: len(v) for k, v in LIBRARIES.items()})
