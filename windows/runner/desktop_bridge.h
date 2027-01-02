#ifndef RUNNER_DESKTOP_BRIDGE_H_
#define RUNNER_DESKTOP_BRIDGE_H_

#include <windows.h>

#include <commdlg.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <mmsystem.h>
#include <shellapi.h>
#include <wincrypt.h>

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <array>
#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <optional>
#include <queue>
#include <string>
#include <vector>

#include "native_perception.h"

// Desktop companion bridge ("ai_girlfriend/desktop").
//
// Everything here uses plain Win32 APIs from the UI thread: no hooks and no
// code injection, so it stays out of the way of games and anti-cheat software.
//   * foreground window / idle time / full-screen detection
//   * screen capture of one monitor, returned as JPEG
//   * small always-on-top "pet" window mode (dragged by hand, any size), show /
//     hide without activation
//   * full screen, and closing to the tray instead of quitting
//   * tray icon with a menu supplied by Dart
//   * push-to-talk key polling (GetAsyncKeyState, not a keyboard hook)
//   * microphone capture (waveIn, 16 kHz mono 16-bit PCM)
class DesktopBridge {
 public:
  DesktopBridge(flutter::BinaryMessenger* messenger, HWND window);
  ~DesktopBridge();

  DesktopBridge(const DesktopBridge&) = delete;
  DesktopBridge& operator=(const DesktopBridge&) = delete;

  // Gives the bridge a chance to consume a top-level window message.
  std::optional<LRESULT> HandleMessage(HWND hwnd,
                                       UINT message,
                                       WPARAM wparam,
                                       LPARAM lparam);

 private:
  struct TrayItem {
    std::string id;
    std::wstring label;
    bool checked = false;
    // Items with the same group share one submenu with this title.
    std::wstring group;
  };

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  flutter::EncodableMap ForegroundInfo();
  flutter::EncodableMap WindowRect();
  bool CaptureScreen(int max_width,
                     int max_pixels,
                     int quality,
                     std::vector<uint8_t>* jpeg,
                     std::vector<uint8_t>* thumb,
                     int* out_width,
                     int* out_height,
                     const std::vector<int>& crops = {},
                     std::vector<uint8_t>* detail = nullptr);
  // The window the user is working in: the foreground one, or the first one
  // behind ours while the user is typing to the companion.
  HWND WorkTargetWindow() const;
  // The parts of our own window that are really on screen (screen pixels),
  // leaving out whatever other windows cover.
  std::vector<RECT> OwnVisibleRects() const;
  bool InitDxgiForMonitor(HMONITOR monitor);
  void ReleaseDxgi();
  bool CaptureMonitorDxgi(HMONITOR monitor,
                          int target_width,
                          int target_height,
                          HBITMAP* out_bitmap);
  bool CaptureMonitorBgra(HMONITOR monitor,
                          bool mask_self,
                          std::vector<uint8_t>* bgra,
                          int* out_width,
                          int* out_height);
  void HandleReadWorkContext(
      const flutter::EncodableMap* args,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void HandleCaptureApexHud(
      const flutter::EncodableMap* args,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void EnqueueAsyncResult(
      std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> result,
      flutter::EncodableValue value);
  void DrainAsyncResults();

  // |figure| is where she stands inside the window. All sizes are logical
  // pixels; calling it again while on only changes the size and keeps her feet
  // where they are.
  void SetPetMode(bool enabled, int width, int height, const RECT& figure,
                  bool see_through);
  // Puts the pet window so that she stands on |pet_foot_|, all of her on the
  // screen, and tells Dart which parts of the window are off the screen.
  void PlacePet(UINT flags);
  // Dragging follows the real cursor: "start", "move", "end".
  void DragPet(const std::string& phase);
  // Back to the lower right corner.
  void ResetPetPosition();
  // Logical pixels per centimetre on the monitor the window is on.
  double PixelsPerCm() const;
  // Removes the window background, so only what is drawn stays on the desktop.
  void SetSeeThrough(bool enabled);
  // Clicks outside these areas (client pixels) go to whatever is behind.
  void SetHitRegions(std::vector<RECT> regions);
  void PollPetCursor();
  void SetClickThrough(bool enabled);
  void SaveWindowState();
  void SetWindowVisible(bool visible);
  // The whole monitor, without a title bar.
  void SetFullscreen(bool enabled);
  // Tells Dart when other windows cover ours completely (nothing to draw then).
  void PollCovered();

  void SetTray(bool enabled, const std::wstring& tooltip);
  void AddTrayIcon();
  void ShowTrayMenu();
  std::string TrackTrayMenu();
  static LRESULT CALLBACK TrayWindowProc(HWND hwnd,
                                         UINT message,
                                         WPARAM wparam,
                                         LPARAM lparam);

  void SetPushToTalkKey(int virtual_key);
  void PollPushToTalkKey();

  // Recording devices: id, name, isDefault, muted, volume.
  flutter::EncodableList MicDevices();
  // [device] is an id from MicDevices; empty or unplugged means the default.
  bool MicStart(const std::wstring& device);
  void MicStop();
  void OnMicData(WAVEHDR* header);

  bool ProtectBytes(const std::vector<uint8_t>& plain,
                    std::vector<uint8_t>* cipher);
  bool UnprotectBytes(const std::vector<uint8_t>& cipher,
                      std::vector<uint8_t>* plain);
  std::optional<std::string> PickFile(const std::wstring& title,
                                      const std::wstring& filter_spec);
  std::optional<std::string> SaveFile(const std::wstring& title,
                                      const std::wstring& default_name,
                                      const std::wstring& filter_spec);
  bool ReadClipboardImageJpeg(int max_width,
                              int quality,
                              std::vector<uint8_t>* jpeg);

  void Invoke(const char* method, flutter::EncodableValue argument);

  HWND window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  ULONG_PTR gdiplus_token_ = 0;

  // Pet mode.
  bool pet_mode_ = false;
  WINDOWPLACEMENT saved_placement_{};
  LONG_PTR saved_style_ = 0;
  LONG_PTR saved_ex_style_ = 0;
  bool see_through_ = false;
  // Logical size of the pet window and where she stands in it.
  SIZE pet_size_{};
  RECT pet_figure_{};
  // Between her feet, screen pixels.
  POINT pet_foot_{};
  bool pet_foot_known_ = false;
  bool pet_dragging_ = false;
  POINT pet_drag_offset_{};

  // Full screen.
  bool fullscreen_ = false;
  WINDOWPLACEMENT windowed_placement_{};
  LONG_PTR windowed_style_ = 0;

  // The close button only hides the window while the tray icon is there.
  bool close_to_tray_ = false;
  bool quitting_ = false;
  // The next SetWindowVisible(true) was asked for from the tray.
  bool bring_to_front_ = false;
  bool covered_ = false;

  bool click_through_ = false;
  bool pet_hover_ = false;
  std::vector<RECT> hit_regions_;

  // Tray. The icon and its menu belong to a small window of their own: a menu
  // owned by the main window closes whenever that one is hidden or changed.
  HWND tray_window_ = nullptr;
  bool menu_open_ = false;
  bool menu_again_ = false;
  bool tray_added_ = false;
  NOTIFYICONDATAW tray_data_{};
  std::vector<TrayItem> tray_items_;
  UINT taskbar_created_message_ = 0;

  // Push-to-talk.
  int ptt_key_ = 0;
  bool ptt_down_ = false;
  // Left Ctrl is also half of every shortcut: it only counts after being held
  // alone for a moment, and pressing anything else takes it back.
  ULONGLONG left_ctrl_since_ = 0;
  bool left_ctrl_spoiled_ = false;

  // Microphone.
  static constexpr size_t kMicBufferCount = 4;
  static constexpr size_t kMicBufferBytes = 3200;  // 100 ms at 16 kHz mono
  HWAVEIN wave_in_ = nullptr;
  bool mic_running_ = false;
  std::array<WAVEHDR, kMicBufferCount> mic_headers_{};
  std::array<std::vector<char>, kMicBufferCount> mic_buffers_;

  // DXGI Desktop Duplication state (automatically falls back to GDI on error).
  ID3D11Device* dxgi_device_ = nullptr;
  ID3D11DeviceContext* dxgi_context_ = nullptr;
  IDXGIOutputDuplication* dxgi_dupl_ = nullptr;
  ID3D11Texture2D* dxgi_staging_ = nullptr;
  HMONITOR dxgi_monitor_ = nullptr;
  int dxgi_width_ = 0;
  int dxgi_height_ = 0;
  bool dxgi_has_frame_ = false;

  // Native text perception (UIA / WinRT OCR / Apex HUD).
  struct PendingAsyncResult {
    std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
    flutter::EncodableValue value;
  };
  std::shared_ptr<std::atomic<bool>> alive_ =
      std::make_shared<std::atomic<bool>>(true);
  std::atomic<bool> work_ocr_busy_{false};
  std::atomic<bool> apex_hud_busy_{false};
  std::mutex async_mutex_;
  std::queue<PendingAsyncResult> async_results_;
  uint32_t last_clipboard_seq_ = 0;
  uint64_t last_apex_tr_hash_ = 0;
  uint64_t last_apex_ct_hash_ = 0;
  std::unique_ptr<NativePerception> perception_;
};

#endif  // RUNNER_DESKTOP_BRIDGE_H_
