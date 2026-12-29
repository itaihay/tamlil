# Offer a larger speech model beside the one in the app, run by whisper.cpp

The speech model that is part of the app, ivrit.ai's `zipformer2-66m-streaming-he`, is 72 MB and fast. ivrit.ai's `whisper-large-v3-turbo` makes fewer mistakes in [their benchmark](https://github.com/ivrit-ai/hebrew-asr-bench), by about 4 to 18% depending on the audio, but is 1.6 GB and slower. Whether that is worth it shows only on a person's own **Recordings**, on their phone. So Tamlil offers it as a choice in Settings (#156), downloads it by the rules of [ADR 0007](0007-download-the-summary-model.md), and can transcribe a **Recording** again with the other model. Both **Transcripts** are kept, each with how long it took, and the person switches between them. The small model stays the default.

It is run by whisper.cpp, for which ivrit.ai publishes the model as one file. whisper.cpp is heard half a minute at a time. A small voice activity model, Silero VAD, says where somebody speaks, and Tamlil gives whisper.cpp only stretches with speech in them that end in a pause.

## Considered Options

- **Replace the model in the app.** Rejected for the build size that ADR 0007 gives, and because it is not known yet whether it is better on real **Recordings**.
- **The full `whisper-large-v3`.** Rejected: twice the size again and slower, for differences that are small in the benchmark.
- **WhisperKit or MLX.** Rejected: each needs the model converted to another format, which ivrit.ai does not publish, and the GPU or the Neural Engine, of which iOS refuses an app the GPU in the background.
- **Let whisper.cpp go through a Recording by itself.** Rejected: it made up a sentence in the silence at the end of the reference **Recording**, and misheard a word that this way it does not.
- **Its exact times of words, from what the model attends to.** Rejected: whisper.cpp ends the app if the GPU is refused while it works them out. The times that are used are estimates within each **Segment**.
- **A smaller, quantized file.** Left for later: ivrit.ai publishes none, and the full one has to prove itself first.

## Consequences

- A **Transcript** is saved per speech model, as [ADR 0004](0004-keep-each-entry-in-a-folder.md) foresaw. The **Entry** now records which one is shown. An earlier version of Tamlil shows that of its own model.
- The large model is in memory only while something is transcribed with it, and never beside a summary model.
- In the background it runs on the CPU, which is slower. A stretch that was cut off by leaving the app is heard again.
- whisper.cpp and llama.cpp each bring their own ggml, and Swift cannot import both. A target in C, `WhisperBridge`, declares the little of whisper.cpp that is used.
- If the larger model does not prove itself, removing it leaves the **Transcripts** it made readable.
