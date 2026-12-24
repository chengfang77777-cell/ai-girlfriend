#ifndef RUNNER_NATIVE_PERCEPTION_H_
#define RUNNER_NATIVE_PERCEPTION_H_

#include <windows.h>

#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <queue>
#include <string>
#include <thread>
#include <vector>

#include <condition_variable>

struct WorkTextSnapshot {
  std::string url;
  std::string selected_text;
  std::string focused_text;
  std::string clipboard_text;
  uint32_t clipboard_seq = 0;
  std::string ocr_text;
};

struct ApexHudAnalysis {
  bool hud_detected = false;
  int viewport_width = 0;
  int viewport_height = 0;
  int hp_percent = -1;
  int shield_percent = -1;
  std::string shield_tier;  // none / white / blue / purple / red / gold
  bool knocked = false;
  uint64_t top_right_hash = 0;
  uint64_t center_hash = 0;
  std::string top_right_ocr;
  std::string center_ocr;
};

// Native Windows desktop perception helper:
//   * UI Automation (IUIAutomation) + clipboard text reading (UI STA thread)
//   * Cached WinRT Windows.Media.Ocr engine running on a dedicated MTA thread
//     (zero STA deadlock, zero UI-thread stall, zero C++ exceptions required)
//   * EAC-safe pure-pixel Apex Legends HUD analysis on DXGI/GDI BGRA frames
class NativePerception {
 public:
  NativePerception();
  ~NativePerception();

  NativePerception(const NativePerception&) = delete;
  NativePerception& operator=(const NativePerception&) = delete;

  // Reads UI Automation text + browser URL + clipboard text on the UI thread.
  // |target| is the window the user is working in. While the user types to the
  // companion it sits behind our own window; the control that had the focus the
  // last time |target| was in front is read again then.
  // Never touches game memory or injects into target processes.
  WorkTextSnapshot ReadWorkTextOnUiThread(HWND own_window,
                                          HWND target,
                                          const std::string& process_lower,
                                          uint32_t last_clipboard_seq,
                                          int max_chars = 1400);

  // Runs a background job on the persistent MTA worker thread (WinRT initialized).
  // The callback executes on the worker thread; callers should marshal results
  // back to the UI thread via PostMessage.
  void PostWorkerTask(std::function<void()> task);

  // Must be called from the MTA worker thread (inside PostWorkerTask).
  // Recognizes text from a BGRA8 image buffer using Windows.Media.Ocr.
  std::string RunOcrBgraOnWorker(const uint8_t* bgra,
                                 int width,
                                 int height,
                                 bool prefer_english,
                                 bool upscale_small = true);

  // Must be called from the MTA worker thread (inside PostWorkerTask).
  // Pure pixel + local ROI OCR analysis for Apex Legends (supports 1920x1200
  // 16:10 native, 16:9 letterboxed, 1080p, 2K, 4K).
  ApexHudAnalysis AnalyzeApexHudOnWorker(const std::vector<uint8_t>& bgra,
                                         int width,
                                         int height,
                                         bool run_top_right_ocr,
                                         bool run_center_ocr,
                                         uint64_t prev_top_right_hash,
                                         uint64_t prev_center_hash);

 private:
  struct OcrEngines;

  void WorkerLoop();
  void EnsureUiaOnUiThread();

  // UI Automation instance (UI STA thread only).
  void* uia_raw_ = nullptr;

  // The control last focused in another application's window, and that window.
  void* focused_raw_ = nullptr;
  HWND focused_window_ = nullptr;

  // Persistent MTA worker thread for WinRT OCR & HUD analysis.
  std::unique_ptr<OcrEngines> ocr_;
  std::mutex queue_mutex_;
  std::condition_variable queue_cv_;
  std::queue<std::function<void()>> tasks_;
  bool stopping_ = false;
  std::thread worker_;
};

#endif  // RUNNER_NATIVE_PERCEPTION_H_
