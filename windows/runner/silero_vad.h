#ifndef RUNNER_SILERO_VAD_H_
#define RUNNER_SILERO_VAD_H_

#include <windows.h>

#include <cstddef>
#include <cstdint>
#include <optional>
#include <vector>

struct OrtApi;
struct OrtEnv;
struct OrtSession;
struct OrtSessionOptions;
struct OrtMemoryInfo;

// Native Silero VAD v5 wrapper loaded dynamically via onnxruntime.dll using
// pure C API (no C++ exceptions, safe under _HAS_EXCEPTIONS=0 and /W4 /WX).
class SileroVad {
 public:
  SileroVad() = default;
  ~SileroVad();

  SileroVad(const SileroVad&) = delete;
  SileroVad& operator=(const SileroVad&) = delete;

  // Loads onnxruntime.dll and data/flutter_assets/assets/models/vad/silero_vad.onnx
  // relative to the executable directory. Returns false cleanly if unavailable.
  bool Init();
  void Shutdown();
  void Reset();

  bool IsAvailable() const { return initialized_; }

  // Feeds 16 kHz mono 16-bit PCM samples, runs 512-sample (32 ms) windows with
  // 64-sample context overlap, and returns the peak speech probability [0, 1]
  // observed across complete frames in this chunk (or nullopt if < 512 samples
  // accumulated or VAD is unavailable).
  std::optional<float> ProcessPcm16(const int16_t* samples, size_t count);

 private:
  std::optional<float> RunWindow(const float* frame512);

  HMODULE ort_module_ = nullptr;
  const OrtApi* ort_ = nullptr;
  OrtEnv* env_ = nullptr;
  OrtSessionOptions* session_opts_ = nullptr;
  OrtSession* session_ = nullptr;
  OrtMemoryInfo* mem_info_ = nullptr;
  bool initialized_ = false;

  static constexpr size_t kWindowSamples = 512;
  static constexpr size_t kContextSamples = 64;
  static constexpr size_t kStateSize = 2 * 1 * 128;

  std::vector<float> pending_;
  std::vector<float> context_;
  std::vector<float> state_;
};

#endif  // RUNNER_SILERO_VAD_H_
