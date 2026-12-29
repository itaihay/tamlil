# Read a Summary's text in Batches that fit the phone, and keep llama.cpp's own framework

iOS gives an app in the background no graphics processor, so a **Summary** that goes on there, and everything the summarizing **Action** does, is read and written by the processor instead. #155 asked whether a build of llama.cpp with the fast ARM instructions would make that quicker. Measuring says no, and says the size of the **Batches** the text is read in costs far more.

On the processor Tamlil now reads the text in Batches that begin at 32 tokens, the size the slowest phone was found to get through in time, and grows each Batch in proportion to how quickly the one before it was read, never passing the 512 tokens the model is loaded to take at once. A phone that slows down — because it grew warm, or because iOS took the graphics processor away in the middle of a **Transcript** — is given small Batches again, once the slow one it is on has finished.

The Batch is aimed at four seconds. That number is not read off any phone, since none has been measured: it is a fraction of the half minute after which iOS ends a background task that shows no progress, chosen to leave a phone that suddenly reads seven times slower room to finish the Batch it is on.

llama.cpp's published framework stays as it is. Its phone slice does lack the dot-product and matrix instructions, as #153 reported: Apple's compiler assumes nothing newer than an iPhone 5s for `arm64-apple-ios`, and llama.cpp's build passes it no architecture of its own, while its simulator slice has them because there the compiler assumes the Mac it runs on. But those instructions buy Tamlil almost nothing, because what they speed up in ggml is its *repacked* weights, and Tamlil loads the model without repacking: repacking copies the whole model into memory in place of mapping it from disk, which an 8 GB phone has no room for beside a 4.2 GB model.

## Evidence

Gemma 4, four threads, processor only, on an Apple M2. The absolute numbers are a Mac's and not a phone's; the ratios are what carries.

| | reads, tokens a second | writes, tokens a second |
| --- | ---: | ---: |
| llama.cpp's framework, Batches of 32 — E2B | 18.6 to 23.2 | 8.4 to 12.9 |
| **llama.cpp's framework, Batches of 512 — E2B** | **136.3 and 169.4** | |
| llama.cpp's framework, Batches of 32 — E4B | 11.8 | 6.4 |
| **llama.cpp's framework, Batches of 512 — E4B** | **76.0** | |
| With the dot-product instructions, no repacking — E2B | 32.8 and 23.3, against 35.2 and 19.9 without them | |
| With the dot-product instructions, repacking — E2B | 65.5, against 20.1 without them | 26.5, against 11.1 |

- The Batch size was measured for E2B in both orders, because an hour of benchmarking showed the machine throttles and a run drifts slower the longer it goes on. The two orders agree. The E4B pair comes from the long run and was measured in one order only, so it carries less weight, but it points the same way.
- Without repacking the two builds land inside each other's drift, in alternated and repeated runs. ggml's plain NEON path for these weights does call `ggml_vdotq_s32`, which is a hand-rolled stand-in without the instruction, but it is not where the time goes.
- The matrix instructions (`i8mm`) added nothing beyond the dot-product ones, and could not be shipped anyway: iOS 27 still runs on the iPhone 11 and 12, whose A13 and A14 do not have them, and one binary cannot choose between kernels at run time.
- Both real models wrote a Hebrew Summary of the reference **Recording** in the simulator, E4B included, which did not finish there in #153.

## Considered Options

- **Build llama.cpp ourselves with the fast instructions, pinned by address and SHA-256 in `Package.swift` as its releases are.** Rejected on the evidence above: it buys nothing while the model is loaded without repacking, and it would cost a build of our own to keep, a release to host and a pin to follow. Worth a pull request to llama.cpp, whose iOS build is the thing that is wrong, rather than a build of ours.
- **Turn repacking on and take the dot-product build with it.** Rejected for memory: repacking abandons the mapping from disk that lets iOS count little of the model against the app, which is the only reason a 4.2 GB model loads at all. It could be reconsidered for Gemma 4 E2B alone on a phone with room to spare, once there are measurements from a phone.
- **Several processor backends, chosen at run time.** llama.cpp can build one per instruction set and load the fitting one, which would let the matrix instructions be used on the phones that have them. Rejected as far more machinery than the measurements justify.
- **Ask iOS for the graphics processor in the background.** `BGTaskScheduler.supportedResources` and `BGContinuedProcessingTaskRequest.Resources.gpu` exist from iOS 26, so they are there on iOS 27. Left for later, not rejected: it needs the restricted `com.apple.developer.background-tasks.continued-processing.gpu` entitlement from Apple, Apple says it is not supported on all devices and promises no runtime where the graphics processor is contended, and neither the entitlement nor the answer can be tried in the simulator, which runs no background tasks at all. Whether a given iPhone grants it is still unknown, and only reading `supportedResources` on one will say.
- **One larger fixed Batch, in place of 32.** Rejected: #102 found 512 too slow on the phone, and any fixed number is a guess at a phone that has not been measured. Growing from the safe number makes the guess unnecessary.

## Consequences

- A phone that reads quickly settles on large Batches within a few of them, and one that reads slowly stays where it is, so neither has to be known beforehand.
- The pace is kept between texts, so the parts of a long Transcript are not each read slowly at first while the phone's speed is learned again.
- Progress is reported a Batch at a time, so a quick phone's progress bar moves in larger steps than before.
- `ReadingPace` holds the arithmetic, in the core and apart from llama.cpp, so it is specified by `swift test` on the Mac with no model. It is told the model's own largest Batch, so the two cannot drift apart.
- What the engine does with it — keeping the pace between texts, and leaving it alone on the graphics processor — is not covered by a test, because exercising it needs a model of gigabytes.
- How much of this reaches a real iPhone is still unmeasured: #102's numbers were never taken, and every number here is a Mac's.
