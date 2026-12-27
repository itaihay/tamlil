#!/usr/bin/env python3
"""Summarize Transcripts with every model on the shortlist, to compare them by reading.

    scripts/compare-summaries.py --output <folder> <transcript.txt>...

It writes one page per Transcript, `<folder>/<transcript>.html`, with the Summaries side
by side. A Transcript is the text that Tamlil shares, with or without timestamps.

It needs `llama-server`, from llama.cpp (`brew install llama.cpp`), and about 11 GB for the
models, which are downloaded once. A Summary that is in the folder already is not made
again, so an interrupted run can be repeated. Delete the folder to start over.

The Transcripts and the pages may be private: keep the folder out of the repository.

Nothing here ships in the app. The templates are read from the app's own source, and a long
Transcript is taken in parts as `SummaryParts.swift` does.
"""

from __future__ import annotations

import argparse
import hashlib
import html
import json
import os
import platform
import re
import shutil
import socket
import subprocess
import sys
import textwrap
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEMPLATES = ROOT / "TamlilKit/Sources/TamlilCore/SummaryTemplate.swift"

# Each is pinned to one commit and checked, as the speech model is in fetch-model.sh.
# `origin` is the model that the file was converted from, whose licence applies. `template` is
# the app's template that it writes by, and `notes` the one for the parts of a long text,
# `current` and `notes` if there are none.
MODELS = [
    {
        "name": "Gemma 4 E2B",
        "origin": "google/gemma-4-E2B-it",
        "repository": "unsloth/gemma-4-E2B-it-qat-GGUF",
        "commit": "66a399f68ddd113b06dff02fca9523e55465d11d",
        "file": "gemma-4-E2B-it-qat-UD-Q4_K_XL.gguf",
        "sha256": "e531007218dfab990486a5de7676a6932d6ea8dea233d1f698d7c21cf8a16889",
        "licence": "Apache 2.0",
        "template": "short",
        "notes": "shortNotes",
    },
    {
        "name": "Gemma 4 E4B",
        "origin": "google/gemma-4-E4B-it",
        "repository": "unsloth/gemma-4-E4B-it-qat-GGUF",
        "commit": "8c5a9e4fd5482e2be20fe0bf013b4c262a8f4265",
        "file": "gemma-4-E4B-it-qat-UD-Q4_K_XL.gguf",
        "sha256": "df0fd4ee07072c607c29a0a1cb4f98918426cca12f45a2776bdd6ee6d09a4de3",
        "licence": "Apache 2.0",
    },
    {
        "name": "DictaLM 3.0 1.7B",
        "origin": "dicta-il/DictaLM-3.0-1.7B-Instruct",
        "repository": "Aminadaven/DictaLM-3.0-1.7B-Instruct-GGUF",
        "commit": "4ca7bec6f23931e1eb739d972ececb73439182b6",
        "file": "dictalm-1.7b-q4km.gguf",
        "sha256": "90df40343ae348b49f7429c2ff5da6aa0aa2a2d56c359c625f3cbc37f897396c",
        "licence": "Apache 2.0",
    },
    {
        "name": "Qwen3.5 4B",
        "origin": "Qwen/Qwen3.5-4B",
        "repository": "unsloth/Qwen3.5-4B-GGUF",
        "commit": "e87f176479d0855a907a41277aca2f8ee7a09523",
        "file": "Qwen3.5-4B-Q4_K_M.gguf",
        "sha256": "00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4",
        "licence": "Apache 2.0",
    },
]

# Models that were considered but whose licence does not allow use in a published app, each
# as {"name", "licence", "reason"}. They are never run, and every page names them.
LEFT_OUT: list[dict] = []

# How much a model reads and writes at once, in tokens. It bounds the memory it takes, which
# has to fit an iPhone with 8 GB.
CONTEXT = 8192
ROOM_TO_WRITE = 2048

# The same for every model, and pinned so that a run can be repeated.
SAMPLING = {"temperature": 0.3, "seed": 1}


# MARK: - Templates


def read_templates() -> dict:
    """Return the instructions and fixed word limit of the app's templates, by name."""
    source = TEMPLATES.read_text(encoding="utf-8")
    found = re.findall(
        r'static let (\w+) = SummaryTemplate\(\s*id: "([^"]+)",\s*instructions: """\n'
        r'(.*?)\n *""",\s*length: \.(\w+)(?:\((\d+)\))?\)',
        source,
        re.DOTALL,
    )
    templates = {
        name: {
            "id": identity,
            "instructions": textwrap.dedent(instructions),
            "limit": int(limit) if limit else None,
        }
        for name, identity, instructions, _, limit in found
    }
    if not {"current", "short", "notes", "shortNotes"} <= templates.keys():
        sys.exit(f"error: the templates could not be read from {TEMPLATES}")
    return templates


def word_limit(text: str) -> int:
    """Return how long a Summary of `text` may be, as `SummaryTemplate.Length` does."""
    words = len(text.split())
    return 100 if words <= 600 else 300 if words <= 7_500 else 500


def prompt(template: dict, text: str, limit: int) -> str:
    # No Transcript here comes with a description, so its lines are always left out.
    instructions = re.sub(
        r"^\[רק אם נכתב תיאור:\]\n.*?^\[סוף החלק של התיאור\]\n",
        "",
        template["instructions"],
        flags=re.DOTALL | re.MULTILINE,
    )
    instructions = instructions.replace("{מספר המילים}", str(limit))
    instructions = instructions.replace("{מספר השורות}", str(limit // 20))
    # The text last, so that a place named in it is left as it is.
    return instructions.replace("{הטקסט}", text)


# MARK: - The model


class Writer:
    """Run one model in llama-server, for as long as the `with` block lasts."""

    def __init__(self, server: str, model: Path, log: Path):
        self.command = [server, "--model", str(model), "--ctx-size", str(CONTEXT)]
        # One request at a time, and nothing kept from one to the next, so that the memory
        # measured is what the model needs.
        self.command += ["--parallel", "1", "--cache-ram", "0", "--ctx-checkpoints", "0"]
        # Mapped, the file would be counted beside the copy that llama.cpp rearranges for a CPU.
        self.command += ["--load-mode", "none", "--jinja"]
        self.log = log
        self.peak_memory = 0

    def __enter__(self) -> Writer:
        with socket.socket() as free:
            free.bind(("127.0.0.1", 0))
            port = free.getsockname()[1]
        self.address = f"http://127.0.0.1:{port}"
        with self.log.open("w") as log:
            self.process = subprocess.Popen(
                self.command + ["--host", "127.0.0.1", "--port", str(port)],
                stdout=log,
                stderr=subprocess.STDOUT,
            )
        try:
            self.wait_until_loaded()
        except BaseException:
            self.stop()
            raise
        return self

    def __exit__(self, *_) -> None:
        self.stop()

    def wait_until_loaded(self) -> None:
        for _ in range(600):
            if self.process.poll() is not None:
                sys.exit(f"error: llama-server ended early, see {self.log}")
            try:
                with urllib.request.urlopen(f"{self.address}/health", timeout=5):
                    return
            except (urllib.error.URLError, OSError):
                time.sleep(0.5)
        sys.exit(f"error: the model did not load in time, see {self.log}")

    def stop(self) -> None:
        if self.process.returncode is not None:
            return
        self.process.terminate()
        # Not `wait`, because only this tells what the one process took at most.
        _, status, usage = os.wait4(self.process.pid, 0)
        self.process.returncode = os.WEXITSTATUS(status) if os.WIFEXITED(status) else -1
        # macOS counts bytes and Linux kilobytes.
        self.peak_memory = usage.ru_maxrss * (1 if sys.platform == "darwin" else 1024)

    def ask(self, path: str, body: dict) -> dict:
        request = urllib.request.Request(
            f"{self.address}{path}",
            json.dumps(body).encode(),
            {"Content-Type": "application/json"},
        )
        with urllib.request.urlopen(request, timeout=3600) as response:
            return json.load(response)

    def conversation(self, text: str) -> dict:
        return {
            "messages": [{"role": "user", "content": text}],
            # The models that can think first do not: it takes minutes on a phone.
            "chat_template_kwargs": {"enable_thinking": False},
        }

    def can_read(self, text: str) -> bool:
        whole = self.ask("/apply-template", self.conversation(text))["prompt"]
        tokens = self.ask("/tokenize", {"content": whole, "parse_special": True})["tokens"]
        return len(tokens) + ROOM_TO_WRITE <= CONTEXT

    def write(self, text: str) -> tuple[str, bool]:
        """Return what the model writes, and whether it was cut off for its length."""
        answer = self.ask(
            "/v1/chat/completions",
            {**self.conversation(text), **SAMPLING, "max_tokens": ROOM_TO_WRITE},
        )["choices"][0]
        return (answer["message"]["content"] or "").strip(), answer["finish_reason"] == "length"


# MARK: - Summaries


class NotWritten(Exception):
    """The app would say that the Summary could not be written."""


def divide(text: str, template: dict, writer: Writer) -> list[str]:
    """Divide `text` into parts that can each be read at once, as `SummaryParts.swift` does.

    A part ends where a line does. Only a line that is too long by itself is divided
    between words.
    """

    def fits(lines: list[str]) -> bool:
        return writer.can_read(prompt(template, "\n".join(lines), template["limit"]))

    parts = []
    rest = [line for line in text.splitlines() if line.strip()]
    while rest:
        if not fits(rest[:1]):
            words = rest[0].split()
            if len(words) < 2:
                raise NotWritten("one word is too long to be read")
            middle = len(words) // 2
            rest[:1] = [" ".join(words[:middle]), " ".join(words[middle:])]
            continue
        fitting, too_many = 1, len(rest) + 1
        while too_many - fitting > 1:
            middle = (fitting + too_many) // 2
            if fits(rest[:middle]):
                fitting = middle
            else:
                too_many = middle
        parts.append("\n".join(rest[:fitting]))
        rest = rest[fitting:]
    return parts


def summarize(text: str, templates: dict, writer: Writer) -> dict:
    limit = word_limit(text)
    rounds: list[list[str]] = []
    cut_off = 0
    while not writer.can_read(prompt(templates["current"], text, limit)):
        notes = []
        for part in divide(text, templates["notes"], writer):
            note, was_cut = writer.write(
                prompt(templates["notes"], part, templates["notes"]["limit"])
            )
            notes.append(note)
            cut_off += was_cut
        rounds.append(notes)
        shorter = "\n".join(note for note in notes if note)
        if not shorter or len(shorter) >= len(text):
            raise NotWritten("the notes are no shorter than the text")
        text = shorter
    summary, was_cut = writer.write(prompt(templates["current"], text, limit))
    if not summary:
        raise NotWritten("the model wrote nothing")
    return {"summary": summary, "notes": rounds, "cut_off": cut_off + was_cut}


def run(model: dict, file: Path, text: str, templates: dict, server: str, log: Path) -> dict:
    writer = Writer(server, file, log)
    with writer:
        # Loading is left out: how long it takes depends on what the disk has cached.
        start = time.monotonic()
        try:
            result = summarize(text, templates, writer)
        except NotWritten as failure:
            result = {"failure": str(failure)}
        seconds = time.monotonic() - start
    return {
        **result,
        "seconds": seconds,
        "peak_memory": writer.peak_memory,
        "file_size": file.stat().st_size,
    }


# MARK: - Files


def sha256_of(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as file:
        while block := file.read(1 << 20):
            digest.update(block)
    return digest.hexdigest()


def fetch(model: dict, folder: Path) -> Path:
    """Return the model's file, downloaded and checked."""
    file = folder / model["file"]
    if not file.exists():
        folder.mkdir(parents=True, exist_ok=True)
        partial = file.with_name(file.name + ".partial")
        source = "https://huggingface.co/{repository}/resolve/{commit}/{file}".format(**model)
        print(f"{model['name']}: downloading", flush=True)
        subprocess.run(
            ["curl", "--fail", "--location", "--silent", "--show-error", "--retry", "3"]
            + ["--continue-at", "-", "--output", str(partial), source],
            check=True,
        )
        partial.rename(file)
    if sha256_of(file) != model["sha256"]:
        sys.exit(f"error: {file} is not the pinned file. Delete it and run this again.")
    return file


def fingerprint(model: dict, text: str, templates: dict) -> str:
    """Return a value that changes with anything a Summary is made from."""
    parts = [model["sha256"], text, templates, CONTEXT, ROOM_TO_WRITE, SAMPLING]
    return hashlib.sha256(json.dumps(parts).encode()).hexdigest()


# MARK: - Pages

STYLE = """
:root { color-scheme: light dark; --line: #8884; --soft: #8881; }
body { font: 16px/1.55 system-ui, sans-serif; margin: 24px; }
h1 { font-size: 24px; margin: 0 0 4px; }
.models { display: grid; grid-auto-flow: column; grid-auto-columns: minmax(340px, 1fr);
  gap: 16px; overflow-x: auto; margin: 20px 0; }
.models > section { border: 1px solid var(--line); border-radius: 12px; padding: 16px; }
h2 { font-size: 19px; margin: 0 0 8px; }
dl { display: grid; grid-template-columns: auto 1fr; gap: 2px 12px; font-size: 13px;
  background: var(--soft); border-radius: 8px; padding: 10px; margin: 0 0 12px; }
dt { opacity: .7; }
dd { margin: 0; overflow-wrap: anywhere; }
.warning { font-weight: 600; }
.text h3 { font-size: 16px; margin: 16px 0 4px; }
.text p { margin: 4px 0; }
.text ul { margin: 4px 0; padding-inline-start: 20px; }
details { margin-top: 14px; }
summary { cursor: pointer; }
.whole { white-space: pre-wrap; max-width: 75ch; }
"""


def as_html(text: str) -> str:
    """Return what a model wrote with its headings and lists shown as such."""
    lines = []
    in_list = False
    for line in text.splitlines():
        line = line.strip()
        item = re.match(r"[-*•]\s+(.*)", line)
        if bool(item) != in_list:
            lines.append("<ul>" if item else "</ul>")
            in_list = bool(item)
        shown = html.escape(item.group(1) if item else line)
        shown = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", shown)
        if item:
            lines.append(f"<li>{shown}</li>")
        elif heading := re.match(r"#+\s*(.*)", shown):
            lines.append(f"<h3>{heading.group(1)}</h3>")
        elif shown:
            lines.append(f"<p>{shown}</p>")
    if in_list:
        lines.append("</ul>")
    return '<div class="text" dir="rtl" lang="he">' + "\n".join(lines) + "</div>"


def gigabytes(count: int) -> str:
    return f"{count / 1e9:.2f} GB"


def column(model: dict, result: dict, limit: int) -> str:
    def link(repository: str, commit: str = "") -> str:
        address = f"https://huggingface.co/{repository}" + (f"/tree/{commit}" if commit else "")
        return f'<a href="{address}">{html.escape(commit or repository)}</a>'

    facts = [
        ("Model", link(model["origin"])),
        ("Repository", link(model["repository"])),
        ("Commit", link(model["repository"], model["commit"])),
        ("File", html.escape(model["file"])),
        ("File size", gigabytes(result["file_size"])),
        ("Licence", html.escape(model["licence"])),
        ("Template", html.escape(result["template"])),
        ("Peak memory", gigabytes(result["peak_memory"])),
        ("Time taken", f"{result['seconds']:.0f} seconds"),
    ]
    body = ""
    if "failure" in result:
        body = f'<p class="warning">No Summary: {html.escape(result["failure"])}.</p>'
    else:
        words = len(result["summary"].split())
        facts.append(("Length", f"{words} words, of {limit} allowed"))
        rounds = [f"{len(notes)} part{'s' * (len(notes) > 1)}" for notes in result["notes"]]
        facts.append(("Read in", ", then ".join(rounds) or "one go"))
        if result["cut_off"]:
            body += f'<p class="warning">Cut off for its length {result["cut_off"]} times.</p>'
        body += as_html(result["summary"])
        for number, notes in enumerate(result["notes"], 1):
            shown = "<hr>".join(as_html(note) for note in notes)
            body += f"<details><summary>Notes on the parts, round {number}</summary>{shown}</details>"
    listed = "".join(f"<dt>{name}</dt><dd>{value}</dd>" for name, value in facts)
    return f"<section><h2>{html.escape(model['name'])}</h2><dl>{listed}</dl>{body}</section>"


def page(name: str, text: str, results: list[tuple[dict, dict]]) -> str:
    left_out = "No model was left out for its licence."
    if LEFT_OUT:
        left_out = "Left out, because the licence does not allow use in a published app: "
        left_out += "; ".join(
            html.escape("{name} ({licence}: {reason})".format(**model)) for model in LEFT_OUT
        )
    columns = "".join(column(model, result, word_limit(text)) for model, result in results)
    machine = f"{platform.system()} {platform.machine()}, {os.cpu_count()} cores"
    return f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width">
<title>{html.escape(name)}: Summaries compared</title><style>{STYLE}</style></head><body>
<h1>{html.escape(name)}</h1>
<div>{len(text.split()):,} words. Run with llama.cpp on
{html.escape(machine)}, reading {CONTEXT:,} tokens at once. {left_out}</div>
<div class="models">{columns}</div>
<details><summary>The Transcript</summary>
<div class="whole" dir="rtl" lang="he">{html.escape(text)}</div></details>
</body></html>
"""


# MARK: - Command


def main() -> None:
    parser = argparse.ArgumentParser(description=(__doc__ or "").split("\n")[0])
    parser.add_argument("transcripts", nargs="+", type=Path)
    parser.add_argument("--output", required=True, type=Path, help="where the pages go")
    parser.add_argument(
        "--models",
        type=Path,
        default=Path.home() / "Library/Caches/tamlil-summary-models",
        help="where the models are kept (default: %(default)s)",
    )
    parser.add_argument("--server", default="llama-server", help="llama.cpp's llama-server")
    options = parser.parse_args()

    server = shutil.which(options.server)
    if not server:
        sys.exit("error: llama-server was not found. Install it with: brew install llama.cpp")
    names = [path.stem for path in options.transcripts]
    if len(set(names)) < len(names):
        sys.exit("error: two Transcripts have the same name, and so would their pages")

    templates = read_templates()
    files = [fetch(model, options.models) for model in MODELS]
    for path in options.transcripts:
        text = re.sub(
            r"^\[[\d:]+\] *", "", path.read_text(encoding="utf-8").strip(), flags=re.MULTILINE
        )
        folder = options.output / path.stem
        folder.mkdir(parents=True, exist_ok=True)
        results = []
        for model, file in zip(MODELS, files):
            template = templates[model.get("template", "current")]
            chosen = {"current": template, "notes": templates[model.get("notes", "notes")]}
            kept = folder / f"{file.stem}.json"
            made_from = fingerprint(model, text, chosen)
            result = json.loads(kept.read_text(encoding="utf-8")) if kept.exists() else {}
            if result.get("made_from") != made_from:
                print(f"{path.stem}: {model['name']}", flush=True)
                log = kept.with_suffix(".log")
                result = run(model, file, text, chosen, server, log)
                result["template"] = template["id"]
                result["made_from"] = made_from
                kept.write_text(json.dumps(result, ensure_ascii=False, indent=2), "utf-8")
                print(f"  {result['seconds']:.0f} seconds", flush=True)
            results.append((model, result))
        target = options.output / f"{path.stem}.html"
        target.write_text(page(path.stem, text, results), "utf-8")
        print(f"{target}", flush=True)


if __name__ == "__main__":
    main()
