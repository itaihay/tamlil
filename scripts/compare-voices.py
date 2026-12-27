#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = [
#   "av==19.1.0",
#   "numpy==2.5.5",
#   "scipy==1.18.1",
#   "sherpa-onnx==2.0.4",
# ]
# ///
"""Detect the Speakers of Recordings with every candidate voice model, to compare them.

    scripts/compare-voices.py <folder of Recordings>

For each Recording and each model it prints who speaks when, how many Speakers were found
and how long that took. If `<name>.tsv` lies beside `<name>.m4a`, with columns named start,
end and speaker as in fixtures/conversation.tsv, it also prints the share of the marked
speech that was given to the wrong Speaker.

It needs uv (`brew install uv`), which gets the packages listed above, and about 170 MB for
the models, which are downloaded once. sherpa-onnx is the version that the app pins, so
raise the two together.

The Recordings may be private: keep them, and what is printed, out of the repository.
"""

from __future__ import annotations

import argparse
import csv
import hashlib
import os
import subprocess
import sys
import tarfile
import time
from dataclasses import dataclass
from pathlib import Path

import av
import numpy as np
import sherpa_onnx
from scipy.optimize import linear_sum_assignment

RELEASES = "https://github.com/k2-fsa/sherpa-onnx/releases/download"

# Finds where somebody speaks and where the voice changes. Every candidate is paired with it.
# MIT licence, so it can be bundled in the app.
SEGMENTATION = {
    "name": "pyannote segmentation 3.0",
    "source": "speaker-segmentation-models/sherpa-onnx-pyannote-segmentation-3-0.tar.bz2",
    "member": "sherpa-onnx-pyannote-segmentation-3-0/model.int8.onnx",
    "sha256": "24615ee884c897d9d2ba09bb4d30da6bb1b15e685065962db5b02e76e4996488",
}

# Tell one voice from another. "recongition" is how the release is spelled. All of these
# licences allow bundling in the app, and CC-BY-4.0 also asks for a credit in it.
MODELS = [
    {
        "name": "3D-Speaker eres2net base",
        "source": "speaker-recongition-models/3dspeaker_speech_eres2net_base_200k_sv_zh-cn_16k-common.onnx",
        "sha256": "78d4730ad5a6dc1ed86914e2d76c796c6bfc6852f558dd1cbb9b16abd3c3f672",
        "licence": "Apache 2.0",
    },
    {
        "name": "3D-Speaker CAM++ zh/en",
        "source": "speaker-recongition-models/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx",
        "sha256": "53cab20ba8f2eb2f6e2d89ecc18e88ef3222169b61b4419cbc13666744a4574b",
        "licence": "Apache 2.0",
    },
    {
        "name": "NeMo TitaNet small",
        "source": "speaker-recongition-models/nemo_en_titanet_small.onnx",
        "sha256": "ad4a1802485d8b34c722d2a9d04249662f2ece5d28a7a039063ca22f515a789e",
        "licence": "Apache 2.0",
    },
    {
        "name": "WeSpeaker ResNet34",
        "source": "speaker-recongition-models/wespeaker_en_voxceleb_resnet34.onnx",
        "sha256": "6928c40c3b5c695352998c261cb6f2250c4e52a991e324c0f63c2e10fe7c31f8",
        "licence": "CC-BY-4.0",
    },
    {
        "name": "WeSpeaker ResNet34 LM",
        "source": "speaker-recongition-models/wespeaker_en_voxceleb_resnet34_LM.onnx",
        "sha256": "ce2c5db3fb2c438f1d58de35577c951bc27ea0d41ef74968de4a480a1a59e39b",
        "licence": "CC-BY-4.0",
    },
]

RECORDINGS = {".aac", ".flac", ".m4a", ".mp3", ".mp4", ".ogg", ".opus", ".wav"}

SAMPLE_RATE = 16_000

# Speech is scored in steps of this many seconds.
STEP = 0.01


@dataclass
class Turn:
    """A span in which one Speaker talks. Those of two Speakers can overlap."""

    start: float
    end: float
    speaker: int


# MARK: - Detecting


def read_audio(path: Path) -> np.ndarray:
    """Return a Recording as mono samples at the rate the models expect."""
    resampler = av.AudioResampler(format="flt", layout="mono", rate=SAMPLE_RATE)
    with av.open(str(path)) as container:
        blocks = [
            block.to_ndarray()[0]
            for frame in container.decode(audio=0)
            for block in resampler.resample(frame)
        ]
        blocks += [block.to_ndarray()[0] for block in resampler.resample(None)]
    return np.concatenate(blocks)


def load(segmentation: Path, voices: Path, threshold: float, threads: int):
    """Return the engine's speaker pass with one voice model."""
    configuration = sherpa_onnx.OfflineSpeakerDiarizationConfig(
        segmentation=sherpa_onnx.OfflineSpeakerSegmentationModelConfig(
            pyannote=sherpa_onnx.OfflineSpeakerSegmentationPyannoteModelConfig(
                model=str(segmentation)
            ),
            num_threads=threads,
        ),
        embedding=sherpa_onnx.SpeakerEmbeddingExtractorConfig(
            model=str(voices), num_threads=threads
        ),
        clustering=sherpa_onnx.FastClusteringConfig(num_clusters=-1, threshold=threshold),
    )
    if not configuration.validate():
        sys.exit(f"error: {voices.name} could not be loaded")
    return sherpa_onnx.OfflineSpeakerDiarization(configuration)


def detect(engine, samples: np.ndarray) -> list[Turn]:
    """Return who speaks when, with Speakers numbered from 1 by first appearance."""
    numbers: dict[int, int] = {}
    return [
        Turn(turn.start, turn.end, numbers.setdefault(turn.speaker, len(numbers) + 1))
        for turn in engine.process(samples).sort_by_start_time()
    ]


# MARK: - Scoring


def read_marks(path: Path) -> list[Turn]:
    with path.open(encoding="utf-8", newline="") as file:
        # The words can contain a quotation mark, as in ארה"ב, which quotes nothing.
        rows = csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE)
        return [
            Turn(float(row["start"]), float(row["end"]), int(row["speaker"])) for row in rows
        ]


def grid(turns: list[Turn], steps: int) -> np.ndarray:
    """Return, for every step and Speaker, whether that Speaker is talking."""
    speakers = sorted({turn.speaker for turn in turns})
    talking = np.zeros((steps, len(speakers)), dtype=bool)
    for turn in turns:
        span = slice(round(turn.start / STEP), round(turn.end / STEP))
        talking[span, speakers.index(turn.speaker)] = True
    return talking


def score(marked: list[Turn], found: list[Turn]) -> dict[str, float]:
    """Compare what was found with the marks, as shares of all the marked speech.

    Each marked Speaker is paired with at most one that was found, so as to agree for the
    longest time. `wrong` is speech that was found but given to somebody else, and `missed`
    is speech that was not found, such as one side of cross talk.
    """
    steps = max((round(turn.end / STEP) for turn in marked + found), default=0)
    truth, guess = grid(marked, steps), grid(found, steps)
    agreed = truth.T.astype(int) @ guess.astype(int)
    right = agreed[linear_sum_assignment(agreed, maximize=True)].sum()
    at_once, found_at_once = truth.sum(axis=1), guess.sum(axis=1)
    both = np.minimum(at_once, found_at_once).sum()
    total = at_once.sum()
    return {"wrong": (both - right) / total, "missed": (total - both) / total}


# MARK: - Files


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as file:
        while block := file.read(1 << 20):
            digest.update(block)
    return digest.hexdigest()


def fetch(model: dict, folder: Path) -> Path:
    """Return the model's file, downloaded and checked."""
    file = folder / Path(model["source"]).name
    if not file.exists():
        folder.mkdir(parents=True, exist_ok=True)
        partial = file.with_name(file.name + ".partial")
        print(f"{model['name']}: downloading", file=sys.stderr, flush=True)
        subprocess.run(
            ["curl", "--fail", "--location", "--silent", "--show-error", "--retry", "3"]
            + ["--output", str(partial), f"{RELEASES}/{model['source']}"],
            check=True,
        )
        partial.rename(file)
    if sha256_of(file) != model["sha256"]:
        sys.exit(f"error: {file} is not the pinned file. Delete it and run this again.")
    if "member" not in model:
        return file

    # Extracted again each time, so that only the archive has to be checked.
    extracted = folder / Path(model["member"]).name
    with tarfile.open(file) as archive:
        extracted.write_bytes(archive.extractfile(model["member"]).read())
    return extracted


# MARK: - Printing


def clock(seconds: float) -> str:
    tenths = round(seconds * 10)
    return f"{tenths // 600}:{tenths // 10 % 60:02}.{tenths % 10}"


def report(turns: list[Turn], seconds: float, marked: list[Turn] | None) -> str:
    """Return the outcome of one model on one Recording, in one line."""
    count = len({turn.speaker for turn in turns})
    line = f"{count} Speaker{'' if count == 1 else 's'}"
    if marked:
        line += f" (marked: {len({turn.speaker for turn in marked})})"
    line += f", {seconds:.1f} s"
    if marked:
        shares = score(marked, turns)
        line += f", {shares['wrong']:.1%} to the wrong Speaker, {shares['missed']:.1%} missed"
    return line


def main() -> None:
    parser = argparse.ArgumentParser(description=(__doc__ or "").split("\n")[0])
    parser.add_argument("recordings", type=Path, help="a folder of Recordings")
    parser.add_argument(
        "--threshold",
        type=float,
        default=0.7,
        help="how far apart two voices are before they count as two Speakers; "
        "lower finds more Speakers (default: %(default)s)",
    )
    parser.add_argument(
        "--threads", type=int, default=min(4, os.cpu_count() or 1), help="default: %(default)s"
    )
    parser.add_argument(
        "--models",
        type=Path,
        default=Path.home() / "Library/Caches/tamlil-voice-models",
        help="where the models are kept (default: %(default)s)",
    )
    options = parser.parse_args()

    if not options.recordings.is_dir():
        sys.exit(f"error: {options.recordings} is not a folder")
    paths = sorted(p for p in options.recordings.iterdir() if p.suffix.lower() in RECORDINGS)
    if not paths:
        sys.exit(f"error: there are no Recordings in {options.recordings}")

    segmentation = fetch(SEGMENTATION, options.models)
    files = [fetch(model, options.models) for model in MODELS]

    for path in paths:
        samples = read_audio(path)
        marks = path.with_suffix(".tsv")
        marked = read_marks(marks) if marks.exists() else None
        print(f"\n# {path.name}, {clock(len(samples) / SAMPLE_RATE)}")
        summary = []
        for model, file in zip(MODELS, files):
            engine = load(segmentation, file, options.threshold, options.threads)
            # Loading is left out: how long it takes depends on what the disk has cached.
            start = time.monotonic()
            turns = detect(engine, samples)
            line = report(turns, time.monotonic() - start, marked)
            summary.append(f"{model['name']:26}{line}")
            print(f"\n## {model['name']}: {line}\n")
            for turn in turns:
                print(f"{clock(turn.start):>8} - {clock(turn.end):>8}  Speaker {turn.speaker}")
            sys.stdout.flush()
        print(f"\n## All models on {path.name}\n")
        print("\n".join(summary), flush=True)


if __name__ == "__main__":
    main()
