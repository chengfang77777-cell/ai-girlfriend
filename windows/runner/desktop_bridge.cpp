#include "desktop_bridge.h"

#include <dwmapi.h>
#include <objidl.h>

#include <algorithm>
#include <cmath>
#include <cwctype>

// gdiplus.h relies on the min/max macros that NOMINMAX removes.
namespace Gdiplus {
using std::max;
using std::min;
}  // namespace Gdiplus
#pragma warning(push, 3)
#include <gdiplus.h>
#pragma warning(pop)

#include <flutter/standard_method_codec.h>

#include "resource.h"
#include "utils.h"

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr UINT kTrayMessage = WM_APP + 0x51;
constexpr UINT_PTR kPttTimerId = 0xA11F0001;
constexpr UINT kTrayMenuBaseId = 41000;

#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif

std::wstring Utf16FromUtf8(const std::string& utf8) {
  if (utf8.empty()) {
    return std::wstring();
  }
  const int length = MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (length <= 0) {
    return std::wstring();
  }
  std::wstring utf16(static_cast<size_t>(length), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()),
                      utf16.data(), length);
  return utf16;
}

const EncodableValue* Find(const EncodableMap* map, const char* key) {
  if (!map) {
    return nullptr;
  }
  const auto it = map->find(EncodableValue(std::string(key)));
  return it == map->end() ? nullptr : &it->second;
}

int GetInt(const EncodableMap* map, const char* key, int fallback) {
  const EncodableValue* value = Find(map, key);
  if (!value) {
    return fallback;
  }
  if (const auto* v32 = std::get_if<int32_t>(value)) {
    return *v32;
  }
  if (const auto* v64 = std::get_if<int64_t>(value)) {
    return static_cast<int>(*v64);
  }
  return fallback;
}

bool GetBool(const EncodableMap* map, const char* key, bool fallback) {
  const EncodableValue* value = Find(map, key);
  if (!value) {
    return fallback;
  }
  const auto* flag = std::get_if<bool>(value);
  return flag ? *flag : fallback;
}

std::string GetString(const EncodableMap* map, const char* key) {
  const EncodableValue* value = Find(map, key);
  if (!value) {
    return std::string();
  }
  const auto* text = std::get_if<std::string>(value);
  return text ? *text : std::string();
}

std::wstring ProcessName(DWORD pid) {
  std::wstring name;
  HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (!process) {
    return name;
  }
  wchar_t path[MAX_PATH * 2];
  DWORD size = static_cast<DWORD>(sizeof(path) / sizeof(path[0]));
  if (QueryFullProcessImageNameW(process, 0, path, &size)) {
    const std::wstring full(path, size);
    const size_t slash = full.find_last_of(L"\\/");
    name = slash == std::wstring::npos ? full : full.substr(slash + 1);
    std::transform(name.begin(), name.end(), name.begin(), [](wchar_t c) {
      return static_cast<wchar_t>(std::towlower(c));
    });
  }
  CloseHandle(process);
  return name;
}

bool IsShellWindowClass(const std::wstring& class_name) {
  return class_name == L"Progman" || class_name == L"WorkerW" ||
         class_name == L"Shell_TrayWnd" ||
         class_name == L"Shell_SecondaryTrayWnd" ||
         class_name == L"XamlExplorerHostIslandWindow" ||
         class_name == L"Windows.UI.Core.CoreWindow";
}

bool FindJpegEncoder(CLSID* clsid) {
  UINT count = 0;
  UINT bytes = 0;
  if (Gdiplus::GetImageEncodersSize(&count, &bytes) != Gdiplus::Ok ||
      bytes == 0) {
    return false;
  }
  std::vector<uint8_t> storage(bytes);
  auto* codecs = reinterpret_cast<Gdiplus::ImageCodecInfo*>(storage.data());
  if (Gdiplus::GetImageEncoders(count, bytes, codecs) != Gdiplus::Ok) {
    return false;
  }
  for (UINT i = 0; i < count; ++i) {
    if (wcscmp(codecs[i].MimeType, L"image/jpeg") == 0) {
      *clsid = codecs[i].Clsid;
      return true;
    }
  }
  return false;
}

}  // namespace

DesktopBridge::DesktopBridge(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window) {
  Gdiplus::GdiplusStartupInput startup_input;
  Gdiplus::GdiplusStartup(&gdiplus_token_, &startup_input, nullptr);
  taskbar_created_message_ = RegisterWindowMessageW(L"TaskbarCreated");

  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "ai_girlfriend/desktop",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleMethodCall(call, std::move(result));
  });
}

DesktopBridge::~DesktopBridge() {
  channel_->SetMethodCallHandler(nullptr);
  MicStop();
  SetPushToTalkKey(0);
  SetTray(false, std::wstring());
  if (gdiplus_token_ != 0) {
    Gdiplus::GdiplusShutdown(gdiplus_token_);
  }
}

void DesktopBridge::Invoke(const char* method, EncodableValue argument) {
  if (channel_) {
    channel_->InvokeMethod(method,
                           std::make_unique<EncodableValue>(std::move(argument)));
  }
}

void DesktopBridge::HandleMethodCall(
    const flutter::MethodCall<EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  const std::string& method = call.method_name();
  const auto* args = std::get_if<EncodableMap>(call.arguments());

  if (method == "foregroundInfo") {
    result->Success(EncodableValue(ForegroundInfo()));
  } else if (method == "idleSeconds") {
    LASTINPUTINFO info{};
    info.cbSize = sizeof(info);
    int seconds = 0;
    if (GetLastInputInfo(&info)) {
      seconds = static_cast<int>((GetTickCount() - info.dwTime) / 1000);
    }
    result->Success(EncodableValue(seconds));
  } else if (method == "captureScreen") {
    std::vector<uint8_t> jpeg;
    std::vector<uint8_t> thumb;
    int width = 0;
    int height = 0;
    const int max_width = std::clamp(GetInt(args, "maxWidth", 1280), 320, 3840);
    const int quality = std::clamp(GetInt(args, "quality", 70), 20, 95);
    // 0 = no pixel cap. Vision APIs shrink anything above their own limit, so
    // larger captures only cost upload time.
    const int max_pixels = std::max(0, GetInt(args, "maxPixels", 0));
    if (!CaptureScreen(max_width, max_pixels, quality, &jpeg, &thumb, &width,
                       &height)) {
      result->Error("capture_failed", "Screen capture failed");
      return;
    }
    EncodableMap map;
    map[EncodableValue("jpeg")] = EncodableValue(std::move(jpeg));
    map[EncodableValue("thumb")] = EncodableValue(std::move(thumb));
    map[EncodableValue("width")] = EncodableValue(width);
    map[EncodableValue("height")] = EncodableValue(height);
    result->Success(EncodableValue(std::move(map)));
  } else if (method == "setPetMode") {
    SetPetMode(GetBool(args, "enabled", false), GetInt(args, "width", 340),
               GetInt(args, "height", 500), GetInt(args, "x", 0),
               GetInt(args, "y", 0), Find(args, "x") != nullptr);
    result->Success(EncodableValue(true));
  } else if (method == "setWindowVisible") {
    SetWindowVisible(GetBool(args, "visible", true));
    result->Success(EncodableValue(true));
  } else if (method == "windowRect") {
    result->Success(EncodableValue(WindowRect()));
  } else if (method == "startDrag") {
    ReleaseCapture();
    SendMessage(window_, WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
    result->Success(EncodableValue(true));
  } else if (method == "setTray") {
    tray_items_.clear();
    if (const EncodableValue* items = Find(args, "items")) {
      if (const auto* list = std::get_if<EncodableList>(items)) {
        for (const EncodableValue& entry : *list) {
          const auto* item = std::get_if<EncodableMap>(&entry);
          if (!item) {
            continue;
          }
          TrayItem tray_item;
          tray_item.id = GetString(item, "id");
          tray_item.label = Utf16FromUtf8(GetString(item, "label"));
          tray_item.checked = GetBool(item, "checked", false);
          tray_items_.push_back(std::move(tray_item));
        }
      }
    }
    SetTray(GetBool(args, "enabled", true),
            Utf16FromUtf8(GetString(args, "tooltip")));
    result->Success(EncodableValue(true));
  } else if (method == "notify") {
    Notify(Utf16FromUtf8(GetString(args, "title")),
           Utf16FromUtf8(GetString(args, "text")));
    result->Success(EncodableValue(tray_added_));
  } else if (method == "setPushToTalkKey") {
    SetPushToTalkKey(GetInt(args, "key", 0));
    result->Success(EncodableValue(true));
  } else if (method == "micStart") {
    result->Success(EncodableValue(MicStart()));
  } else if (method == "micStop") {
    MicStop();
    result->Success(EncodableValue(true));
  } else if (method == "quit") {
    result->Success(EncodableValue(true));
    PostMessage(window_, WM_CLOSE, 0, 0);
  } else {
    result->NotImplemented();
  }
}

EncodableMap DesktopBridge::ForegroundInfo() {
  EncodableMap map;
  std::string title;
  std::string process;
  bool fullscreen = false;
  bool is_self = false;

  const HWND foreground = GetForegroundWindow();
  if (foreground) {
    wchar_t text[512];
    const int length = GetWindowTextW(
        foreground, text, static_cast<int>(sizeof(text) / sizeof(text[0])));
    if (length > 0) {
      title = Utf8FromUtf16(text);
    }
    DWORD pid = 0;
    GetWindowThreadProcessId(foreground, &pid);
    is_self = pid == GetCurrentProcessId();
    process = Utf8FromUtf16(ProcessName(pid).c_str());

    wchar_t class_name[128] = L"";
    GetClassNameW(foreground, class_name,
                  static_cast<int>(sizeof(class_name) / sizeof(class_name[0])));
    if (!is_self && !IsShellWindowClass(class_name)) {
      RECT rect{};
      MONITORINFO monitor{};
      monitor.cbSize = sizeof(monitor);
      const HMONITOR handle =
          MonitorFromWindow(foreground, MONITOR_DEFAULTTONEAREST);
      if (GetWindowRect(foreground, &rect) &&
          GetMonitorInfo(handle, &monitor)) {
        const bool covers = rect.left <= monitor.rcMonitor.left &&
                            rect.top <= monitor.rcMonitor.top &&
                            rect.right >= monitor.rcMonitor.right &&
                            rect.bottom >= monitor.rcMonitor.bottom;
        // A maximized normal window only covers the work area; a window that
        // covers the whole monitor without being "zoomed" is full screen.
        fullscreen = covers && !IsZoomed(foreground);
      }
      // Windows' own verdict (the one Focus Assist uses) catches exclusive
      // Direct3D full screen and maximized-borderless cases.
      QUERY_USER_NOTIFICATION_STATE state = QUNS_ACCEPTS_NOTIFICATIONS;
      if (SUCCEEDED(SHQueryUserNotificationState(&state)) &&
          (state == QUNS_BUSY || state == QUNS_RUNNING_D3D_FULL_SCREEN)) {
        fullscreen = true;
      }
    }
  }

  map[EncodableValue("title")] = EncodableValue(title);
  map[EncodableValue("process")] = EncodableValue(process);
  map[EncodableValue("fullscreen")] = EncodableValue(fullscreen);
  map[EncodableValue("isSelf")] = EncodableValue(is_self);
  return map;
}

EncodableMap DesktopBridge::WindowRect() {
  EncodableMap map;
  RECT rect{};
  GetWindowRect(window_, &rect);
  map[EncodableValue("x")] = EncodableValue(static_cast<int>(rect.left));
  map[EncodableValue("y")] = EncodableValue(static_cast<int>(rect.top));
  map[EncodableValue("width")] =
      EncodableValue(static_cast<int>(rect.right - rect.left));
  map[EncodableValue("height")] =
      EncodableValue(static_cast<int>(rect.bottom - rect.top));
  map[EncodableValue("visible")] =
      EncodableValue(IsWindowVisible(window_) != FALSE);
  map[EncodableValue("petMode")] = EncodableValue(pet_mode_);
  return map;
}

bool DesktopBridge::CaptureScreen(int max_width,
                                  int max_pixels,
                                  int quality,
                                  std::vector<uint8_t>* jpeg,
                                  std::vector<uint8_t>* thumb,
                                  int* out_width,
                                  int* out_height) {
  const HWND foreground = GetForegroundWindow();
  const HMONITOR handle = MonitorFromWindow(
      foreground ? foreground : window_, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (!GetMonitorInfo(handle, &monitor)) {
    return false;
  }
  const int source_width = monitor.rcMonitor.right - monitor.rcMonitor.left;
  const int source_height = monitor.rcMonitor.bottom - monitor.rcMonitor.top;
  if (source_width <= 0 || source_height <= 0) {
    return false;
  }
  int width = std::min(source_width, max_width);
  if (max_pixels > 0 &&
      static_cast<long long>(width) *
              MulDiv(source_height, width, source_width) >
          max_pixels) {
    width = std::max(
        1, static_cast<int>(std::sqrt(static_cast<double>(max_pixels) *
                                      source_width / source_height)));
  }
  const int height = std::max(1, MulDiv(source_height, width, source_width));

  const HDC screen = GetDC(nullptr);
  if (!screen) {
    return false;
  }
  const HDC memory = CreateCompatibleDC(screen);
  const HBITMAP bitmap = CreateCompatibleBitmap(screen, width, height);
  const HDC thumb_dc = CreateCompatibleDC(screen);
  const HBITMAP thumb_bitmap = CreateCompatibleBitmap(screen, 16, 16);
  bool ok = memory && bitmap && thumb_dc && thumb_bitmap;

  if (ok) {
    const HGDIOBJ previous = SelectObject(memory, bitmap);
    SetStretchBltMode(memory, HALFTONE);
    SetBrushOrgEx(memory, 0, 0, nullptr);
    ok = StretchBlt(memory, 0, 0, width, height, screen,
                    monitor.rcMonitor.left, monitor.rcMonitor.top, source_width,
                    source_height, SRCCOPY | CAPTUREBLT) != FALSE;

    // Never show the companion her own window.
    RECT own{};
    RECT overlap{};
    if (ok && IsWindowVisible(window_) && !IsIconic(window_) &&
        GetWindowRect(window_, &own) &&
        IntersectRect(&overlap, &own, &monitor.rcMonitor)) {
      RECT scaled{};
      scaled.left =
          MulDiv(overlap.left - monitor.rcMonitor.left, width, source_width);
      scaled.top =
          MulDiv(overlap.top - monitor.rcMonitor.top, height, source_height);
      scaled.right =
          MulDiv(overlap.right - monitor.rcMonitor.left, width, source_width);
      scaled.bottom =
          MulDiv(overlap.bottom - monitor.rcMonitor.top, height, source_height);
      FillRect(memory, &scaled,
               static_cast<HBRUSH>(GetStockObject(GRAY_BRUSH)));
    }

    if (ok) {
      // 16x16 gray thumbnail: lets Dart skip frames that did not change.
      const HGDIOBJ previous_thumb = SelectObject(thumb_dc, thumb_bitmap);
      SetStretchBltMode(thumb_dc, HALFTONE);
      SetBrushOrgEx(thumb_dc, 0, 0, nullptr);
      StretchBlt(thumb_dc, 0, 0, 16, 16, memory, 0, 0, width, height, SRCCOPY);
      SelectObject(thumb_dc, previous_thumb);

      BITMAPINFO info{};
      info.bmiHeader.biSize = sizeof(info.bmiHeader);
      info.bmiHeader.biWidth = 16;
      info.bmiHeader.biHeight = -16;
      info.bmiHeader.biPlanes = 1;
      info.bmiHeader.biBitCount = 32;
      info.bmiHeader.biCompression = BI_RGB;
      uint8_t pixels[16 * 16 * 4] = {};
      if (GetDIBits(thumb_dc, thumb_bitmap, 0, 16, pixels, &info,
                    DIB_RGB_COLORS) == 16) {
        thumb->resize(16 * 16);
        for (size_t i = 0; i < 16 * 16; ++i) {
          const unsigned blue = pixels[i * 4];
          const unsigned green = pixels[i * 4 + 1];
          const unsigned red = pixels[i * 4 + 2];
          (*thumb)[i] =
              static_cast<uint8_t>((blue * 29 + green * 150 + red * 77) >> 8);
        }
      }
    }
    SelectObject(memory, previous);
  }

  if (ok) {
    ok = false;
    CLSID encoder{};
    IStream* stream = nullptr;
    if (FindJpegEncoder(&encoder) &&
        SUCCEEDED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) && stream) {
      Gdiplus::Bitmap image(bitmap, nullptr);
      ULONG quality_value = static_cast<ULONG>(quality);
      Gdiplus::EncoderParameters parameters{};
      parameters.Count = 1;
      parameters.Parameter[0].Guid = Gdiplus::EncoderQuality;
      parameters.Parameter[0].Type = Gdiplus::EncoderParameterValueTypeLong;
      parameters.Parameter[0].NumberOfValues = 1;
      parameters.Parameter[0].Value = &quality_value;
      if (image.Save(stream, &encoder, &parameters) == Gdiplus::Ok) {
        STATSTG stat{};
        HGLOBAL global = nullptr;
        if (SUCCEEDED(stream->Stat(&stat, STATFLAG_NONAME)) &&
            SUCCEEDED(GetHGlobalFromStream(stream, &global)) && global) {
          const size_t size = static_cast<size_t>(stat.cbSize.QuadPart);
          if (const void* data = GlobalLock(global)) {
            const auto* bytes = static_cast<const uint8_t*>(data);
            jpeg->assign(bytes, bytes + size);
            GlobalUnlock(global);
            ok = size > 0;
          }
        }
      }
      stream->Release();
    }
  }

  if (thumb_bitmap) {
    DeleteObject(thumb_bitmap);
  }
  if (thumb_dc) {
    DeleteDC(thumb_dc);
  }
  if (bitmap) {
    DeleteObject(bitmap);
  }
  if (memory) {
    DeleteDC(memory);
  }
  ReleaseDC(nullptr, screen);

  *out_width = width;
  *out_height = height;
  return ok;
}

void DesktopBridge::SetPetMode(bool enabled, int width, int height, int x,
                               int y, bool has_position) {
  const bool visible = IsWindowVisible(window_) != FALSE;
  if (enabled) {
    if (!pet_mode_) {
      saved_placement_.length = sizeof(saved_placement_);
      GetWindowPlacement(window_, &saved_placement_);
      saved_style_ = GetWindowLongPtr(window_, GWL_STYLE);
      saved_ex_style_ = GetWindowLongPtr(window_, GWL_EXSTYLE);
    }
    const int dpi = static_cast<int>(GetDpiForWindow(window_));
    const int pixel_width = MulDiv(width, dpi, 96);
    const int pixel_height = MulDiv(height, dpi, 96);
    int left = x;
    int top = y;
    if (!has_position) {
      MONITORINFO monitor{};
      monitor.cbSize = sizeof(monitor);
      GetMonitorInfo(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST),
                     &monitor);
      const int margin = MulDiv(24, dpi, 96);
      left = monitor.rcWork.right - pixel_width - margin;
      top = monitor.rcWork.bottom - pixel_height - margin;
    }
    // The taskbar only re-reads the tool-window style of a hidden window.
    if (visible) {
      ShowWindow(window_, SW_HIDE);
    }
    SetWindowLongPtr(window_, GWL_STYLE, WS_POPUP | WS_CLIPCHILDREN);
    SetWindowLongPtr(window_, GWL_EXSTYLE,
                     (saved_ex_style_ & ~static_cast<LONG_PTR>(WS_EX_APPWINDOW)) |
                         WS_EX_TOOLWINDOW | WS_EX_TOPMOST);
    SetWindowPos(window_, HWND_TOPMOST, left, top, pixel_width, pixel_height,
                 SWP_FRAMECHANGED | SWP_NOACTIVATE);
    const int corner = 2;  // DWMWCP_ROUND
    DwmSetWindowAttribute(window_, DWMWA_WINDOW_CORNER_PREFERENCE, &corner,
                          sizeof(corner));
    if (visible) {
      ShowWindow(window_, SW_SHOWNOACTIVATE);
    }
    pet_mode_ = true;
  } else if (pet_mode_) {
    if (visible) {
      ShowWindow(window_, SW_HIDE);
    }
    SetWindowLongPtr(window_, GWL_STYLE,
                     saved_style_ & ~static_cast<LONG_PTR>(WS_VISIBLE));
    SetWindowLongPtr(window_, GWL_EXSTYLE, saved_ex_style_);
    SetWindowPos(window_, HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED | SWP_NOACTIVATE);
    const int corner = 0;  // DWMWCP_DEFAULT
    DwmSetWindowAttribute(window_, DWMWA_WINDOW_CORNER_PREFERENCE, &corner,
                          sizeof(corner));
    if (!visible) {
      saved_placement_.showCmd = SW_HIDE;
    } else if (saved_placement_.showCmd == SW_SHOWMINIMIZED ||
               saved_placement_.showCmd == SW_HIDE) {
      saved_placement_.showCmd = SW_SHOWNORMAL;
    }
    SetWindowPlacement(window_, &saved_placement_);
    pet_mode_ = false;
  }
}

void DesktopBridge::SetWindowVisible(bool visible) {
  if (visible) {
    if (IsIconic(window_)) {
      ShowWindow(window_, SW_SHOWNOACTIVATE);
    } else if (!IsWindowVisible(window_)) {
      ShowWindow(window_, SW_SHOWNA);
    }
  } else {
    ShowWindow(window_, SW_HIDE);
  }
}

void DesktopBridge::SetTray(bool enabled, const std::wstring& tooltip) {
  if (!enabled) {
    if (tray_added_) {
      Shell_NotifyIconW(NIM_DELETE, &tray_data_);
      tray_added_ = false;
    }
    return;
  }
  tray_data_ = {};
  tray_data_.cbSize = sizeof(tray_data_);
  tray_data_.hWnd = window_;
  tray_data_.uID = 1;
  tray_data_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_data_.uCallbackMessage = kTrayMessage;
  tray_data_.hIcon =
      LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcsncpy_s(tray_data_.szTip, tooltip.c_str(), _TRUNCATE);
  if (tray_added_) {
    Shell_NotifyIconW(NIM_MODIFY, &tray_data_);
  } else {
    tray_added_ = Shell_NotifyIconW(NIM_ADD, &tray_data_) != FALSE;
  }
}

void DesktopBridge::Notify(const std::wstring& title,
                           const std::wstring& text) {
  if (!tray_added_ || text.empty()) {
    return;
  }
  NOTIFYICONDATAW data = tray_data_;
  data.uFlags = NIF_INFO;
  wcsncpy_s(data.szInfoTitle, title.c_str(), _TRUNCATE);
  wcsncpy_s(data.szInfo, text.c_str(), _TRUNCATE);
  // Quiet hours / focus assist (e.g. a full-screen game) keep it silent.
  data.dwInfoFlags = NIIF_INFO | NIIF_RESPECT_QUIET_TIME;
  Shell_NotifyIconW(NIM_MODIFY, &data);
}

void DesktopBridge::ShowTrayMenu() {
  if (tray_items_.empty()) {
    return;
  }
  const HMENU menu = CreatePopupMenu();
  if (!menu) {
    return;
  }
  for (size_t i = 0; i < tray_items_.size(); ++i) {
    const TrayItem& item = tray_items_[i];
    if (item.label == L"-") {
      AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    } else {
      AppendMenuW(menu, MF_STRING | (item.checked ? MF_CHECKED : MF_UNCHECKED),
                  kTrayMenuBaseId + static_cast<UINT>(i), item.label.c_str());
    }
  }
  POINT cursor{};
  GetCursorPos(&cursor);
  // Required so the menu closes when the user clicks elsewhere.
  SetForegroundWindow(window_);
  const UINT command = static_cast<UINT>(TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY, cursor.x, cursor.y,
      0, window_, nullptr));
  DestroyMenu(menu);
  PostMessage(window_, WM_NULL, 0, 0);
  if (command >= kTrayMenuBaseId &&
      command < kTrayMenuBaseId + tray_items_.size()) {
    Invoke("onTrayCommand",
           EncodableValue(tray_items_[command - kTrayMenuBaseId].id));
  }
}

void DesktopBridge::SetPushToTalkKey(int virtual_key) {
  if (ptt_key_ != 0) {
    KillTimer(window_, kPttTimerId);
  }
  if (ptt_down_) {
    ptt_down_ = false;
    Invoke("onPttKey", EncodableValue(false));
  }
  ptt_key_ = virtual_key > 0 && virtual_key < 256 ? virtual_key : 0;
  if (ptt_key_ != 0) {
    SetTimer(window_, kPttTimerId, 30, nullptr);
  }
}

void DesktopBridge::PollPushToTalkKey() {
  if (ptt_key_ == 0) {
    return;
  }
  const bool down = (GetAsyncKeyState(ptt_key_) & 0x8000) != 0;
  if (down != ptt_down_) {
    ptt_down_ = down;
    Invoke("onPttKey", EncodableValue(down));
  }
}

bool DesktopBridge::MicStart() {
  if (wave_in_) {
    return true;
  }
  WAVEFORMATEX format{};
  format.wFormatTag = WAVE_FORMAT_PCM;
  format.nChannels = 1;
  format.nSamplesPerSec = 16000;
  format.wBitsPerSample = 16;
  format.nBlockAlign = 2;
  format.nAvgBytesPerSec = 32000;
  if (waveInOpen(&wave_in_, WAVE_MAPPER, &format,
                 reinterpret_cast<DWORD_PTR>(window_), 0,
                 CALLBACK_WINDOW) != MMSYSERR_NOERROR) {
    wave_in_ = nullptr;
    return false;
  }
  mic_running_ = true;
  for (size_t i = 0; i < kMicBufferCount; ++i) {
    mic_buffers_[i].assign(kMicBufferBytes, 0);
    mic_headers_[i] = {};
    mic_headers_[i].lpData = mic_buffers_[i].data();
    mic_headers_[i].dwBufferLength = static_cast<DWORD>(kMicBufferBytes);
    waveInPrepareHeader(wave_in_, &mic_headers_[i], sizeof(WAVEHDR));
    waveInAddBuffer(wave_in_, &mic_headers_[i], sizeof(WAVEHDR));
  }
  if (waveInStart(wave_in_) != MMSYSERR_NOERROR) {
    MicStop();
    return false;
  }
  return true;
}

void DesktopBridge::MicStop() {
  if (!wave_in_) {
    return;
  }
  mic_running_ = false;
  waveInReset(wave_in_);
  for (size_t i = 0; i < kMicBufferCount; ++i) {
    waveInUnprepareHeader(wave_in_, &mic_headers_[i], sizeof(WAVEHDR));
  }
  waveInClose(wave_in_);
  wave_in_ = nullptr;
}

void DesktopBridge::OnMicData(WAVEHDR* header) {
  // Buffers flushed by waveInReset arrive after the device is closed.
  if (!mic_running_ || !wave_in_ || !header) {
    return;
  }
  if (header->dwBytesRecorded > 0) {
    const auto* begin = reinterpret_cast<const uint8_t*>(header->lpData);
    std::vector<uint8_t> chunk(begin, begin + header->dwBytesRecorded);
    Invoke("onMicChunk", EncodableValue(std::move(chunk)));
  }
  waveInAddBuffer(wave_in_, header, sizeof(WAVEHDR));
}

std::optional<LRESULT> DesktopBridge::HandleMessage(HWND hwnd,
                                                    UINT message,
                                                    WPARAM wparam,
                                                    LPARAM lparam) {
  if (hwnd != window_) {
    return std::nullopt;
  }
  if (message == kTrayMessage) {
    const UINT event = LOWORD(lparam);
    if (event == WM_LBUTTONUP) {
      Invoke("onTrayCommand", EncodableValue(std::string("click")));
    } else if (event == WM_RBUTTONUP || event == WM_CONTEXTMENU) {
      ShowTrayMenu();
    }
    return 0;
  }
  if (message == WM_TIMER && wparam == kPttTimerId) {
    PollPushToTalkKey();
    return 0;
  }
  if (message == MM_WIM_DATA) {
    OnMicData(reinterpret_cast<WAVEHDR*>(lparam));
    return 0;
  }
  if (taskbar_created_message_ != 0 && message == taskbar_created_message_ &&
      tray_added_) {
    // Explorer restarted: the icon has to be registered again.
    tray_added_ = Shell_NotifyIconW(NIM_ADD, &tray_data_) != FALSE;
  }
  return std::nullopt;
}
