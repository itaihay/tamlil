#include "WhisperBridge.h"

#include <TargetConditionals.h>

// There is no whisper.cpp for the Mac here, where only TamlilCore is tested.
#if TARGET_OS_IOS

#include <whisper/whisper.h>

// It writes a lot, and what goes wrong is told by what it returns.
static void write_nothing(enum ggml_log_level level, const char *text, void *data) {}

BridgedWhisper bridge_load_whisper(const char *path, bool uses_gpu) {
  whisper_log_set(write_nothing, NULL);
  struct whisper_context_params params = whisper_context_default_params();
  params.use_gpu = uses_gpu;
  // whisper.cpp can time words better than it does without this, by what the model attends to.
  // But it ends the app if the GPU is refused while it does.
  params.dtw_token_timestamps = false;
  return whisper_init_from_file_with_params(path, params);
}

void bridge_free_whisper(BridgedWhisper whisper) { whisper_free(whisper); }

// Let whisper.cpp begin to hear the audio once. It would go on by itself with the little that is
// left after the last words, and make up some for that.
static bool begins_pass(
    struct whisper_context *whisper, struct whisper_state *state, void *has_begun) {
  bool begins = !*(bool *)has_begun;
  *(bool *)has_begun = true;
  return begins;
}

bool bridge_hear(
    BridgedWhisper whisper, const float *samples, int count, int beams, int threads,
    bool (*stops)(void *), void *context) {
  struct whisper_full_params params =
      whisper_full_default_params(WHISPER_SAMPLING_BEAM_SEARCH);
  params.beam_search.beam_size = beams;
  params.n_threads = threads;
  params.language = "he";
  // What was said before can send it round in circles.
  params.no_context = true;
  params.token_timestamps = true;
  params.print_progress = false;
  params.print_timestamps = false;
  bool has_begun = false;
  params.encoder_begin_callback = begins_pass;
  params.encoder_begin_callback_user_data = &has_begun;
  params.abort_callback = stops;
  params.abort_callback_user_data = context;
  return whisper_full(whisper, params, samples, count) == 0;
}

int bridge_segment_count(BridgedWhisper whisper) { return whisper_full_n_segments(whisper); }

int64_t bridge_segment_start(BridgedWhisper whisper, int segment) {
  return whisper_full_get_segment_t0(whisper, segment);
}

int64_t bridge_segment_end(BridgedWhisper whisper, int segment) {
  return whisper_full_get_segment_t1(whisper, segment);
}

const char *bridge_segment_text(BridgedWhisper whisper, int segment) {
  return whisper_full_get_segment_text(whisper, segment);
}

int bridge_token_count(BridgedWhisper whisper, int segment) {
  return whisper_full_n_tokens(whisper, segment);
}

const char *bridge_token(BridgedWhisper whisper, int segment, int token, int64_t *start) {
  whisper_token_data data = whisper_full_get_token_data(whisper, segment, token);
  // Those from there on are marks, such as that of a time.
  if (data.id >= whisper_token_eot(whisper)) return NULL;
  *start = data.t0;
  return whisper_full_get_token_text(whisper, segment, token);
}

BridgedVoices bridge_load_voices(const char *path) {
  whisper_log_set(write_nothing, NULL);
  struct whisper_vad_context_params params = whisper_vad_default_context_params();
  // It is so small that the CPU is fast enough, and is never refused.
  params.use_gpu = false;
  params.n_threads = 2;
  return whisper_vad_init_from_file_with_params(path, params);
}

void bridge_free_voices(BridgedVoices voices) { whisper_vad_free(voices); }

BridgedSpeech bridge_find_speech(BridgedVoices voices, const float *samples, int count) {
  return whisper_vad_segments_from_samples(
      voices, whisper_vad_default_params(), samples, count);
}

int bridge_speech_count(BridgedSpeech speech) {
  return whisper_vad_segments_n_segments(speech);
}

double bridge_speech_start(BridgedSpeech speech, int index) {
  return whisper_vad_segments_get_segment_t0(speech, index);
}

double bridge_speech_end(BridgedSpeech speech, int index) {
  return whisper_vad_segments_get_segment_t1(speech, index);
}

void bridge_free_speech(BridgedSpeech speech) { whisper_vad_free_segments(speech); }

#endif
