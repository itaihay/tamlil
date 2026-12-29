// The little of whisper.cpp that Tamlil uses, declared without its own headers.
//
// whisper.cpp and llama.cpp each bring a version of ggml, whose types differ, and Swift cannot
// import both into one app. So only WhisperBridge.c sees the headers of whisper.cpp.
//
// All times are in hundredths of a second.

#ifndef WHISPER_BRIDGE_H
#define WHISPER_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/// A Whisper model in memory.
typedef struct whisper_context *BridgedWhisper;

/// A model in memory that tells where somebody speaks.
typedef struct whisper_vad_context *BridgedVoices;

/// Where somebody speaks in some audio.
typedef struct whisper_vad_segments *BridgedSpeech;

/// Load the model in the file `path`, or return NULL if that cannot be done.
BridgedWhisper _Nullable bridge_load_whisper(const char *_Nonnull path, bool uses_gpu);
void bridge_free_whisper(BridgedWhisper _Nonnull whisper);

/// Recognize the Hebrew in `count` samples of 16 kHz, of up to half a minute, and return whether
/// that could be done. `beams` is how many ways to go on are weighed at each word.
///
/// `stops` is called with `context` before each step, on this thread, and ends the work if it
/// returns true.
bool bridge_hear(
    BridgedWhisper _Nonnull whisper, const float *_Nonnull samples, int count, int beams,
    int threads, bool (*_Nonnull stops)(void *_Nullable context), void *_Nullable context);

/// What was recognized last.
int bridge_segment_count(BridgedWhisper _Nonnull whisper);
int64_t bridge_segment_start(BridgedWhisper _Nonnull whisper, int segment);
int64_t bridge_segment_end(BridgedWhisper _Nonnull whisper, int segment);
const char *_Nullable bridge_segment_text(BridgedWhisper _Nonnull whisper, int segment);
int bridge_token_count(BridgedWhisper _Nonnull whisper, int segment);

/// Return the text of a token and set `start` to its time, or return NULL if it is a mark and
/// no part of the text.
const char *_Nullable bridge_token(
    BridgedWhisper _Nonnull whisper, int segment, int token, int64_t *_Nonnull start);

BridgedVoices _Nullable bridge_load_voices(const char *_Nonnull path);
void bridge_free_voices(BridgedVoices _Nonnull voices);

/// Tell where somebody speaks in `count` samples of 16 kHz, or return NULL if that cannot be
/// done. The caller frees it.
BridgedSpeech _Nullable bridge_find_speech(
    BridgedVoices _Nonnull voices, const float *_Nonnull samples, int count);
int bridge_speech_count(BridgedSpeech _Nonnull speech);
double bridge_speech_start(BridgedSpeech _Nonnull speech, int index);
double bridge_speech_end(BridgedSpeech _Nonnull speech, int index);
void bridge_free_speech(BridgedSpeech _Nonnull speech);

#endif
