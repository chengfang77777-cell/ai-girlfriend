#include "desktop_bridge.h"

#include <dwmapi.h>
#include <objidl.h>
#include <endpointvolume.h>
#include <mmdeviceapi.h>
// Needs the property key macros that mmdeviceapi.h brings in.
#include <functiondiscoverykeys_devpkey.h>
#include <mmddk.h>
#include <wrl/client.h>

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
#include "window_state.h"

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr UINT kTrayMessage = WM_APP + 0x51;
constexpr UINT kShowMenuMessage = WM_APP + 0x53;
constexpr wchar_t kTrayWindowClass[] = L"AI_GIRLFRIEND_TRAY";
constexpr UINT kAsyncResultMessage = WM_APP + 0x52;
constexpr UINT_PTR kPttTimerId = 0xA11F0001;
constexpr UINT_PTR kPetCursorTimerId = 0xA11F0002;
constexpr UINT_PTR kCoveredTimerId = 0xA11F0003;
// How long left Ctrl has to be held alone before it means "talk".
constexpr ULONGLONG kLeftCtrlHoldMs = 300;
constexpr UINT kTrayMenuBaseId = 41000;

// Smallest size of the normal window, in logical pixels.
constexpr int kMinWidth = 420;
constexpr int kMinHeight = 560;

#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif
#ifndef DWMWA_BORDER_COLOR
#define DWMWA_BORDER_COLOR 34
#endif

// SetWindowCompositionAttribute is exported by user32 but not declared in the
// SDK. It is what lets a window that draws with alpha show the desktop behind.
struct AccentPolicy {
  int state;
  int flags;
  int gradient_color;
  int animation_id;
};
struct CompositionAttribute {
  int attribute;
  void* data;
  ULONG size;
};
constexpr int kAccentDisabled = 0;
constexpr int kAccentTransparentGradient = 2;
constexpr int kAttributeAccentPolicy = 19;

bool SetAccent(HWND window, int state) {
  using Function = BOOL(WINAPI*)(HWND, CompositionAttribute*);
  static const auto function = reinterpret_cast<Function>(GetProcAddress(
      GetModuleHandleW(L"user32.dll"), "SetWindowCompositionAttribute"));
  if (!function) {
    return false;
  }
  AccentPolicy policy{state, 2, 0, 0};
  CompositionAttribute attribute{kAttributeAccentPolicy, &policy,
                                 sizeof(policy)};
  return function(window, &attribute) != FALSE;
}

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
         class_name == L"NotifyIconOverflowWindow" ||
         class_name == L"TopLevelWindowForOverflowXamlIsland" ||
         class_name == L"Windows.UI.Core.CoreWindow";
}

bool IsCloaked(HWND window) {
  int cloaked = 0;
  return SUCCEEDED(DwmGetWindowAttribute(window, DWMWA_CLOAKED, &cloaked,
                                         sizeof(cloaked))) &&
         cloaked != 0;
}

// Window bounds without the invisible resize borders.
bool VisibleBounds(HWND window, RECT* bounds) {
  return SUCCEEDED(DwmGetWindowAttribute(window, DWMWA_EXTENDED_FRAME_BOUNDS,
                                         bounds, sizeof(*bounds))) ||
         GetWindowRect(window, bounds) != FALSE;
}

std::wstring WindowClass(HWND window) {
  wchar_t name[128] = L"";
  GetClassNameW(window, name, static_cast<int>(sizeof(name) / sizeof(name[0])));
  return name;
}

// Whether the taskbar or the flyout with the hidden tray icons is at |point|.
bool TaskbarAt(POINT point) {
  constexpr const wchar_t* kClasses[] = {
      L"Shell_TrayWnd", L"Shell_SecondaryTrayWnd", L"NotifyIconOverflowWindow",
      L"TopLevelWindowForOverflowXamlIsland"};
  for (const wchar_t* class_name : kClasses) {
    for (HWND window = FindWindowExW(nullptr, nullptr, class_name, nullptr);
         window; window = FindWindowExW(nullptr, window, class_name, nullptr)) {
      RECT rect{};
      if (IsWindowVisible(window) && !IsCloaked(window) &&
          GetWindowRect(window, &rect) && PtInRect(&rect, point)) {
        return true;
      }
    }
  }
  return false;
}

// Whether |window| hides what is behind it. Click-through and translucent
// overlays (recording tools, frame counters) do not.
bool HidesWhatIsBehind(HWND window, const RECT& bounds) {
  const LONG_PTR style = GetWindowLongPtr(window, GWL_EXSTYLE);
  if (style & WS_EX_TRANSPARENT) {
    return false;
  }
  if (style & WS_EX_LAYERED) {
    BYTE alpha = 0;
    DWORD flags = 0;
    if (!GetLayeredWindowAttributes(window, nullptr, &alpha, &flags) ||
        (flags & LWA_COLORKEY) || ((flags & LWA_ALPHA) && alpha < 255)) {
      return false;
    }
  }
  // A window over the whole monitor that is not the active one is an overlay.
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (window != GetForegroundWindow() &&
      GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST),
                     &monitor) &&
      bounds.left <= monitor.rcMonitor.left &&
      bounds.top <= monitor.rcMonitor.top &&
      bounds.right >= monitor.rcMonitor.right &&
      bounds.bottom >= monitor.rcMonitor.bottom) {
    return false;
  }
  return true;
}

// Whether any key or mouse button other than Ctrl is down.
bool AnotherKeyDown() {
  for (int key = VK_LBUTTON; key < 0xFF; ++key) {
    if (key == VK_CONTROL || key == VK_LCONTROL || key == VK_RCONTROL) {
      continue;
    }
    if ((GetAsyncKeyState(key) & 0x8000) != 0) {
      return true;
    }
  }
  return false;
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

// Encodes a bitmap that is not selected into any DC.
bool EncodeJpeg(HBITMAP bitmap, int quality, std::vector<uint8_t>* out) {
  CLSID encoder{};
  IStream* stream = nullptr;
  if (!FindJpegEncoder(&encoder) ||
      FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) || !stream) {
    return false;
  }
  bool ok = false;
  {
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
          out->assign(bytes, bytes + size);
          GlobalUnlock(global);
          ok = size > 0;
        }
      }
    }
  }
  stream->Release();
  return ok;
}

// Copies |parts| of |source| into a new bitmap; each part is a source rect and
// the rect it is stretched to.
HBITMAP ComposeBitmap(HDC screen,
                      HBITMAP source,
                      int width,
                      int height,
                      const std::vector<std::pair<RECT, RECT>>& parts) {
  const HDC from = CreateCompatibleDC(screen);
  const HDC to = CreateCompatibleDC(screen);
  HBITMAP target = CreateCompatibleBitmap(screen, width, height);
  if (from && to && target) {
    const HGDIOBJ old_from = SelectObject(from, source);
    const HGDIOBJ old_to = SelectObject(to, target);
    PatBlt(to, 0, 0, width, height, BLACKNESS);
    SetStretchBltMode(to, HALFTONE);
    SetBrushOrgEx(to, 0, 0, nullptr);
    for (const auto& [src, dst] : parts) {
      StretchBlt(to, dst.left, dst.top, dst.right - dst.left,
                 dst.bottom - dst.top, from, src.left, src.top,
                 src.right - src.left, src.bottom - src.top, SRCCOPY);
    }
    SelectObject(from, old_from);
    SelectObject(to, old_to);
  }
  if (from) {
    DeleteDC(from);
  }
  if (to) {
    DeleteDC(to);
  }
  return target;
}

// Magnifies the given regions (left, top, width, height in thousandths of the
// frame) and stacks them top to bottom, so small HUD text stays readable.
bool EncodeCrops(HDC screen,
                 HBITMAP source,
                 int width,
                 int height,
                 const std::vector<int>& crops,
                 int quality,
                 std::vector<uint8_t>* out) {
  constexpr int kColumn = 960;
  constexpr int kGap = 8;
  constexpr int kMaxHeight = 1600;
  std::vector<std::pair<RECT, RECT>> parts;
  int y = 0;
  for (size_t i = 0; i + 3 < crops.size(); i += 4) {
    RECT src{};
    src.left = std::clamp(MulDiv(crops[i], width, 1000), 0, width);
    src.top = std::clamp(MulDiv(crops[i + 1], height, 1000), 0, height);
    src.right =
        std::clamp(MulDiv(crops[i] + crops[i + 2], width, 1000), 0, width);
    src.bottom =
        std::clamp(MulDiv(crops[i + 1] + crops[i + 3], height, 1000), 0, height);
    const int w = src.right - src.left;
    const int h = src.bottom - src.top;
    if (w < 16 || h < 16) {
      continue;
    }
    const double scale = std::min(2.5, static_cast<double>(kColumn) / w);
    RECT dst{0, y, static_cast<LONG>(w * scale),
             y + static_cast<LONG>(h * scale)};
    if (dst.bottom > kMaxHeight) {
      break;
    }
    parts.emplace_back(src, dst);
    y = dst.bottom + kGap;
  }
  if (parts.empty()) {
    return false;
  }
  const HBITMAP collage =
      ComposeBitmap(screen, source, kColumn, y - kGap, parts);
  if (!collage) {
    return false;
  }
  const bool ok = EncodeJpeg(collage, quality, out);
  DeleteObject(collage);
  return ok;
}

}  // namespace

DesktopBridge::DesktopBridge(flutter::BinaryMessenger* messenger, HWND window)
    : window_(window), perception_(std::make_unique<NativePerception>()) {
  Gdiplus::GdiplusStartupInput startup_input;
  Gdiplus::GdiplusStartup(&gdiplus_token_, &startup_input, nullptr);
  taskbar_created_message_ = RegisterWindowMessageW(L"TaskbarCreated");
  WNDCLASSW tray_class{};
  tray_class.lpfnWndProc = TrayWindowProc;
  tray_class.hInstance = GetModuleHandle(nullptr);
  tray_class.lpszClassName = kTrayWindowClass;
  RegisterClassW(&tray_class);
  // Never shown. Not a message-only window: those cannot come to the front,
  // which the menu needs, and do not hear that Explorer restarted.
  tray_window_ =
      CreateWindowExW(WS_EX_TOOLWINDOW, kTrayWindowClass, L"", WS_POPUP, 0, 0,
                      0, 0, nullptr, nullptr, tray_class.hInstance, this);

  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "ai_girlfriend/desktop",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    HandleMethodCall(call, std::move(result));
  });
  SetTimer(window_, kCoveredTimerId, 400, nullptr);
}

DesktopBridge::~DesktopBridge() {
  *alive_ = false;
  KillTimer(window_, kCoveredTimerId);
  channel_->SetMethodCallHandler(nullptr);
  perception_.reset();
  DrainAsyncResults();
  MicStop();
  ReleaseDxgi();
  SetPushToTalkKey(0);
  SetTray(false, std::wstring());
  if (tray_window_) {
    SetWindowLongPtr(tray_window_, GWLP_USERDATA, 0);
    DestroyWindow(tray_window_);
  }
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
    std::vector<int> crops;
    if (const EncodableValue* value = Find(args, "crops")) {
      if (const auto* list = std::get_if<EncodableList>(value)) {
        for (const EncodableValue& entry : *list) {
          const auto* number = std::get_if<int32_t>(&entry);
          crops.push_back(number ? *number : 0);
        }
      }
    }
    std::vector<uint8_t> detail;
    if (!CaptureScreen(max_width, max_pixels, quality, &jpeg, &thumb, &width,
                       &height, crops, &detail)) {
      result->Error("capture_failed", "Screen capture failed");
      return;
    }
    EncodableMap map;
    map[EncodableValue("jpeg")] = EncodableValue(std::move(jpeg));
    map[EncodableValue("thumb")] = EncodableValue(std::move(thumb));
    map[EncodableValue("detail")] = EncodableValue(std::move(detail));
    map[EncodableValue("width")] = EncodableValue(width);
    map[EncodableValue("height")] = EncodableValue(height);
    result->Success(EncodableValue(std::move(map)));
  } else if (method == "setPetMode") {
    const int width = GetInt(args, "width", 340);
    const int height = GetInt(args, "height", 500);
    const RECT figure{GetInt(args, "figureLeft", 0),
                      GetInt(args, "figureTop", 0),
                      GetInt(args, "figureRight", width),
                      GetInt(args, "figureBottom", height)};
    SetPetMode(GetBool(args, "enabled", false), width, height, figure,
               GetBool(args, "seeThrough", false));
    result->Success(EncodableValue(true));
  } else if (method == "petDrag") {
    DragPet(GetString(args, "phase"));
    result->Success(EncodableValue(true));
  } else if (method == "resetPetPosition") {
    ResetPetPosition();
    result->Success(EncodableValue(true));
  } else if (method == "pixelsPerCm") {
    result->Success(EncodableValue(PixelsPerCm()));
  } else if (method == "showMenu") {
    // Answer first: the menu stays open until something is chosen.
    result->Success(EncodableValue(true));
    PostMessage(tray_window_, kShowMenuMessage, 0, 0);
  } else if (method == "setHitRegions") {
    // A flat list of logical pixels: left, top, width, height, ...
    std::vector<RECT> regions;
    if (const EncodableValue* value = Find(args, "rects")) {
      if (const auto* list = std::get_if<EncodableList>(value)) {
        const int dpi = static_cast<int>(GetDpiForWindow(window_));
        std::vector<int> numbers;
        for (const EncodableValue& entry : *list) {
          const auto* number = std::get_if<int32_t>(&entry);
          numbers.push_back(number ? MulDiv(*number, dpi, 96) : 0);
        }
        for (size_t i = 0; i + 3 < numbers.size(); i += 4) {
          regions.push_back(RECT{numbers[i], numbers[i + 1],
                                 numbers[i] + numbers[i + 2],
                                 numbers[i + 1] + numbers[i + 3]});
        }
      }
    }
    SetHitRegions(std::move(regions));
    result->Success(EncodableValue(true));
  } else if (method == "setWindowVisible") {
    SetWindowVisible(GetBool(args, "visible", true));
    result->Success(EncodableValue(true));
  } else if (method == "setFullscreen") {
    SetFullscreen(GetBool(args, "enabled", false));
    result->Success(EncodableValue(fullscreen_));
  } else if (method == "setCloseToTray") {
    close_to_tray_ = GetBool(args, "enabled", false);
    result->Success(EncodableValue(true));
  } else if (method == "windowRect") {
    result->Success(EncodableValue(WindowRect()));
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
          tray_item.group = Utf16FromUtf8(GetString(item, "group"));
          tray_items_.push_back(std::move(tray_item));
        }
      }
    }
    SetTray(GetBool(args, "enabled", true),
            Utf16FromUtf8(GetString(args, "tooltip")));
    result->Success(EncodableValue(true));
  } else if (method == "setPushToTalkKey") {
    SetPushToTalkKey(GetInt(args, "key", 0));
    result->Success(EncodableValue(true));
  } else if (method == "micDevices") {
    result->Success(EncodableValue(MicDevices()));
  } else if (method == "micStart") {
    result->Success(EncodableValue(
        MicStart(Utf16FromUtf8(GetString(args, "device")))));
  } else if (method == "micStop") {
    MicStop();
    result->Success(EncodableValue(true));
  } else if (method == "quit") {
    result->Success(EncodableValue(true));
    quitting_ = true;
    PostMessage(window_, WM_CLOSE, 0, 0);
  } else if (method == "protectBytes") {
    const auto* data_val = Find(args, "data");
    const auto* bytes = data_val ? std::get_if<std::vector<uint8_t>>(data_val) : nullptr;
    std::vector<uint8_t> cipher;
    if (!bytes || !ProtectBytes(*bytes, &cipher)) {
      result->Error("dpapi_failed", "CryptProtectData failed");
      return;
    }
    result->Success(EncodableValue(std::move(cipher)));
  } else if (method == "unprotectBytes") {
    const auto* data_val = Find(args, "data");
    const auto* bytes = data_val ? std::get_if<std::vector<uint8_t>>(data_val) : nullptr;
    std::vector<uint8_t> plain;
    if (!bytes || !UnprotectBytes(*bytes, &plain)) {
      result->Error("dpapi_failed", "CryptUnprotectData failed");
      return;
    }
    result->Success(EncodableValue(std::move(plain)));
  } else if (method == "pickFile") {
    const auto picked = PickFile(Utf16FromUtf8(GetString(args, "title")),
                                 Utf16FromUtf8(GetString(args, "filter")));
    result->Success(picked ? EncodableValue(*picked) : EncodableValue());
  } else if (method == "saveFile") {
    const auto saved = SaveFile(Utf16FromUtf8(GetString(args, "title")),
                                Utf16FromUtf8(GetString(args, "defaultName")),
                                Utf16FromUtf8(GetString(args, "filter")));
    result->Success(saved ? EncodableValue(*saved) : EncodableValue());
  } else if (method == "readClipboardImage") {
    const int max_width = std::clamp(GetInt(args, "maxWidth", 1920), 320, 3840);
    const int quality = std::clamp(GetInt(args, "quality", 85), 30, 95);
    std::vector<uint8_t> jpeg;
    if (!ReadClipboardImageJpeg(max_width, quality, &jpeg)) {
      result->Success(EncodableValue());
      return;
    }
    result->Success(EncodableValue(std::move(jpeg)));
  } else if (method == "readWorkContext") {
    HandleReadWorkContext(args, std::move(result));
  } else if (method == "captureApexHud") {
    HandleCaptureApexHud(args, std::move(result));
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
      bool covers = false;
      const HMONITOR handle =
          MonitorFromWindow(foreground, MONITOR_DEFAULTTONEAREST);
      if (GetWindowRect(foreground, &rect) &&
          GetMonitorInfo(handle, &monitor)) {
        covers = rect.left <= monitor.rcMonitor.left &&
                            rect.top <= monitor.rcMonitor.top &&
                            rect.right >= monitor.rcMonitor.right &&
                            rect.bottom >= monitor.rcMonitor.bottom;
        // A maximized normal window only covers the work area; a window that
        // covers the whole monitor without being "zoomed" is full screen.
        fullscreen = covers && !IsZoomed(foreground);
      }
      // Windows' own verdict (the one Focus Assist uses) catches exclusive
      // Direct3D full screen and maximized-borderless cases. BUSY is also
      // reported while any overlay covers the monitor (recorders, remote
      // control), so it only counts when the foreground window does too.
      QUERY_USER_NOTIFICATION_STATE state = QUNS_ACCEPTS_NOTIFICATIONS;
      if (SUCCEEDED(SHQueryUserNotificationState(&state)) &&
          ((state == QUNS_BUSY && covers) ||
           state == QUNS_RUNNING_D3D_FULL_SCREEN)) {
        fullscreen = true;
      }
    }
  }

  map[EncodableValue("title")] = EncodableValue(title);
  map[EncodableValue("process")] = EncodableValue(process);
  map[EncodableValue("fullscreen")] = EncodableValue(fullscreen);
  map[EncodableValue("isSelf")] = EncodableValue(is_self);
  map[EncodableValue("selfMinimized")] =
      EncodableValue(IsIconic(window_) != FALSE);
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

void DesktopBridge::ReleaseDxgi() {
  if (dxgi_staging_) {
    dxgi_staging_->Release();
    dxgi_staging_ = nullptr;
  }
  if (dxgi_dupl_) {
    dxgi_dupl_->Release();
    dxgi_dupl_ = nullptr;
  }
  if (dxgi_context_) {
    dxgi_context_->Release();
    dxgi_context_ = nullptr;
  }
  if (dxgi_device_) {
    dxgi_device_->Release();
    dxgi_device_ = nullptr;
  }
  dxgi_monitor_ = nullptr;
  dxgi_width_ = 0;
  dxgi_height_ = 0;
  dxgi_has_frame_ = false;
}

bool DesktopBridge::InitDxgiForMonitor(HMONITOR monitor) {
  if (dxgi_dupl_ && dxgi_monitor_ == monitor) {
    return true;
  }
  ReleaseDxgi();

  IDXGIFactory1* factory = nullptr;
  if (FAILED(CreateDXGIFactory1(__uuidof(IDXGIFactory1),
                                reinterpret_cast<void**>(&factory))) ||
      !factory) {
    return false;
  }

  IDXGIAdapter1* target_adapter = nullptr;
  IDXGIOutput* target_output = nullptr;
  for (UINT ai = 0;; ++ai) {
    IDXGIAdapter1* adapter = nullptr;
    if (factory->EnumAdapters1(ai, &adapter) == DXGI_ERROR_NOT_FOUND) {
      break;
    }
    for (UINT oi = 0;; ++oi) {
      IDXGIOutput* output = nullptr;
      if (adapter->EnumOutputs(oi, &output) == DXGI_ERROR_NOT_FOUND) {
        break;
      }
      DXGI_OUTPUT_DESC desc{};
      if (SUCCEEDED(output->GetDesc(&desc)) && desc.Monitor == monitor) {
        target_adapter = adapter;
        target_output = output;
        break;
      }
      output->Release();
    }
    if (target_output) {
      break;
    }
    adapter->Release();
  }
  factory->Release();

  if (!target_adapter || !target_output) {
    if (target_output) target_output->Release();
    if (target_adapter) target_adapter->Release();
    return false;
  }

  D3D_FEATURE_LEVEL level = D3D_FEATURE_LEVEL_11_0;
  const HRESULT dev_hr = D3D11CreateDevice(
      target_adapter, D3D_DRIVER_TYPE_UNKNOWN, nullptr, 0, nullptr, 0,
      D3D11_SDK_VERSION, &dxgi_device_, &level, &dxgi_context_);
  target_adapter->Release();
  if (FAILED(dev_hr) || !dxgi_device_ || !dxgi_context_) {
    target_output->Release();
    ReleaseDxgi();
    return false;
  }

  IDXGIOutput1* output1 = nullptr;
  const HRESULT qi_hr = target_output->QueryInterface(
      __uuidof(IDXGIOutput1), reinterpret_cast<void**>(&output1));
  target_output->Release();
  if (FAILED(qi_hr) || !output1) {
    ReleaseDxgi();
    return false;
  }

  const HRESULT dup_hr = output1->DuplicateOutput(dxgi_device_, &dxgi_dupl_);
  output1->Release();
  if (FAILED(dup_hr) || !dxgi_dupl_) {
    ReleaseDxgi();
    return false;
  }

  DXGI_OUTDUPL_DESC dupl_desc{};
  dxgi_dupl_->GetDesc(&dupl_desc);
  dxgi_width_ = static_cast<int>(dupl_desc.ModeDesc.Width);
  dxgi_height_ = static_cast<int>(dupl_desc.ModeDesc.Height);
  if (dxgi_width_ <= 0 || dxgi_height_ <= 0) {
    ReleaseDxgi();
    return false;
  }

  D3D11_TEXTURE2D_DESC tex_desc{};
  tex_desc.Width = static_cast<UINT>(dxgi_width_);
  tex_desc.Height = static_cast<UINT>(dxgi_height_);
  tex_desc.MipLevels = 1;
  tex_desc.ArraySize = 1;
  tex_desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
  tex_desc.SampleDesc.Count = 1;
  tex_desc.Usage = D3D11_USAGE_STAGING;
  tex_desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
  if (FAILED(dxgi_device_->CreateTexture2D(&tex_desc, nullptr, &dxgi_staging_)) ||
      !dxgi_staging_) {
    ReleaseDxgi();
    return false;
  }

  dxgi_monitor_ = monitor;
  return true;
}

bool DesktopBridge::CaptureMonitorDxgi(HMONITOR monitor,
                                         int target_width,
                                         int target_height,
                                         HBITMAP* out_bitmap) {
  if (!out_bitmap || !InitDxgiForMonitor(monitor)) {
    return false;
  }

  IDXGIResource* resource = nullptr;
  DXGI_OUTDUPL_FRAME_INFO frame_info{};
  HRESULT hr = dxgi_dupl_->AcquireNextFrame(50, &frame_info, &resource);
  if (hr == DXGI_ERROR_WAIT_TIMEOUT) {
    hr = dxgi_dupl_->AcquireNextFrame(100, &frame_info, &resource);
  }
  if (hr == DXGI_ERROR_ACCESS_LOST || hr == DXGI_ERROR_INVALID_CALL) {
    ReleaseDxgi();
    return false;
  }
  if (FAILED(hr) || !resource) {
    return false;
  }

  ID3D11Texture2D* frame_tex = nullptr;
  const HRESULT tex_hr = resource->QueryInterface(
      __uuidof(ID3D11Texture2D), reinterpret_cast<void**>(&frame_tex));
  resource->Release();
  if (FAILED(tex_hr) || !frame_tex) {
    dxgi_dupl_->ReleaseFrame();
    return false;
  }

  dxgi_context_->CopyResource(dxgi_staging_, frame_tex);
  dxgi_has_frame_ = true;
  frame_tex->Release();
  dxgi_dupl_->ReleaseFrame();

  D3D11_MAPPED_SUBRESOURCE mapped{};
  if (FAILED(dxgi_context_->Map(dxgi_staging_, 0, D3D11_MAP_READ, 0, &mapped)) ||
      !mapped.pData) {
    return false;
  }

  BITMAPINFO src_info{};
  src_info.bmiHeader.biSize = sizeof(src_info.bmiHeader);
  src_info.bmiHeader.biWidth = dxgi_width_;
  src_info.bmiHeader.biHeight = -dxgi_height_;
  src_info.bmiHeader.biPlanes = 1;
  src_info.bmiHeader.biBitCount = 32;
  src_info.bmiHeader.biCompression = BI_RGB;

  const HDC screen = GetDC(nullptr);
  if (!screen) {
    dxgi_context_->Unmap(dxgi_staging_, 0);
    return false;
  }
  const HDC dst_dc = CreateCompatibleDC(screen);
  const HBITMAP dst_bmp = CreateCompatibleBitmap(screen, target_width, target_height);
  bool copied = false;
  if (dst_dc && dst_bmp) {
    const HGDIOBJ prev = SelectObject(dst_dc, dst_bmp);
    SetStretchBltMode(dst_dc, HALFTONE);
    SetBrushOrgEx(dst_dc, 0, 0, nullptr);
    // StretchDIBits handles arbitrary row pitch by copying row by row if needed.
    if (mapped.RowPitch == static_cast<UINT>(dxgi_width_ * 4)) {
      copied = StretchDIBits(dst_dc, 0, 0, target_width, target_height, 0, 0,
                             dxgi_width_, dxgi_height_, mapped.pData, &src_info,
                             DIB_RGB_COLORS, SRCCOPY) > 0;
    } else {
      std::vector<uint8_t> packed(static_cast<size_t>(dxgi_width_) * dxgi_height_ * 4);
      const auto* src_bytes = static_cast<const uint8_t*>(mapped.pData);
      const size_t row_bytes = static_cast<size_t>(dxgi_width_) * 4;
      for (int y = 0; y < dxgi_height_; ++y) {
        memcpy(packed.data() + static_cast<size_t>(y) * row_bytes,
               src_bytes + static_cast<size_t>(y) * mapped.RowPitch, row_bytes);
      }
      copied = StretchDIBits(dst_dc, 0, 0, target_width, target_height, 0, 0,
                             dxgi_width_, dxgi_height_, packed.data(), &src_info,
                             DIB_RGB_COLORS, SRCCOPY) > 0;
    }
    SelectObject(dst_dc, prev);
  }
  if (dst_dc) DeleteDC(dst_dc);
  ReleaseDC(nullptr, screen);
  dxgi_context_->Unmap(dxgi_staging_, 0);

  if (!copied) {
    if (dst_bmp) DeleteObject(dst_bmp);
    return false;
  }
  *out_bitmap = dst_bmp;
  return true;
}

HWND DesktopBridge::WorkTargetWindow() const {
  const HWND foreground = GetForegroundWindow();
  DWORD pid = 0;
  if (foreground) {
    GetWindowThreadProcessId(foreground, &pid);
    if (pid != GetCurrentProcessId()) {
      return foreground;
    }
  }
  for (HWND window = GetWindow(window_, GW_HWNDNEXT); window;
       window = GetWindow(window, GW_HWNDNEXT)) {
    if (!IsWindowVisible(window) || IsIconic(window) || IsCloaked(window) ||
        IsShellWindowClass(WindowClass(window)) ||
        (GetWindowLongPtr(window, GWL_EXSTYLE) &
         (WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE))) {
      continue;
    }
    GetWindowThreadProcessId(window, &pid);
    RECT bounds{};
    if (pid == GetCurrentProcessId() || !VisibleBounds(window, &bounds) ||
        bounds.right - bounds.left < 200 || bounds.bottom - bounds.top < 120) {
      continue;
    }
    return window;
  }
  return nullptr;
}

std::vector<RECT> DesktopBridge::OwnVisibleRects() const {
  std::vector<RECT> rects;
  RECT own{};
  if (!IsWindowVisible(window_) || IsIconic(window_) ||
      !VisibleBounds(window_, &own)) {
    return rects;
  }
  const HRGN region = CreateRectRgnIndirect(&own);
  for (HWND above = GetWindow(window_, GW_HWNDPREV); above;
       above = GetWindow(above, GW_HWNDPREV)) {
    DWORD pid = 0;
    GetWindowThreadProcessId(above, &pid);
    RECT bounds{};
    RECT overlap{};
    if (pid == GetCurrentProcessId() || !IsWindowVisible(above) ||
        IsIconic(above) || IsCloaked(above) ||
        IsShellWindowClass(WindowClass(above)) ||
        !VisibleBounds(above, &bounds) ||
        !IntersectRect(&overlap, &bounds, &own) ||
        !HidesWhatIsBehind(above, bounds)) {
      continue;
    }
    const HRGN cover = CreateRectRgnIndirect(&bounds);
    CombineRgn(region, region, cover, RGN_DIFF);
    DeleteObject(cover);
  }
  const DWORD size = GetRegionData(region, 0, nullptr);
  if (size > 0) {
    std::vector<uint8_t> storage(size);
    auto* data = reinterpret_cast<RGNDATA*>(storage.data());
    if (GetRegionData(region, size, data) > 0) {
      const auto* first = reinterpret_cast<const RECT*>(data->Buffer);
      rects.assign(first, first + data->rdh.nCount);
    }
  }
  DeleteObject(region);
  return rects;
}

bool DesktopBridge::CaptureScreen(int max_width,
                                  int max_pixels,
                                  int quality,
                                  std::vector<uint8_t>* jpeg,
                                  std::vector<uint8_t>* thumb,
                                  int* out_width,
                                  int* out_height,
                                  const std::vector<int>& crops,
                                  std::vector<uint8_t>* detail) {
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
  int height = std::max(1, MulDiv(source_height, width, source_width));
  const int view_width = width;
  const int view_height = height;
  const bool with_crops = detail && crops.size() >= 4;
  if (with_crops) {
    width = source_width;
    height = source_height;
  }

  const HDC screen = GetDC(nullptr);
  if (!screen) {
    return false;
  }
  const HDC memory = CreateCompatibleDC(screen);
  HBITMAP bitmap = nullptr;
  bool ok = CaptureMonitorDxgi(handle, width, height, &bitmap);
  if (!ok) {
    bitmap = CreateCompatibleBitmap(screen, width, height);
  }
  const HDC thumb_dc = CreateCompatibleDC(screen);
  const HBITMAP thumb_bitmap = CreateCompatibleBitmap(screen, 16, 16);
  const bool ready = memory && bitmap && thumb_dc && thumb_bitmap;

  if (ready) {
    const HGDIOBJ previous = SelectObject(memory, bitmap);
    if (!ok) {
      SetStretchBltMode(memory, HALFTONE);
      SetBrushOrgEx(memory, 0, 0, nullptr);
      ok = StretchBlt(memory, 0, 0, width, height, screen,
                      monitor.rcMonitor.left, monitor.rcMonitor.top, source_width,
                      source_height, SRCCOPY | CAPTUREBLT) != FALSE;
    }

    // Never show the companion her own window.
    for (const RECT& own : OwnVisibleRects()) {
      RECT overlap{};
      if (!ok || !IntersectRect(&overlap, &own, &monitor.rcMonitor)) {
        continue;
      }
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
  } else {
    ok = false;
  }

  if (ok && with_crops) {
    // One grab, two pictures: the whole frame scaled down, and the HUD regions
    // magnified from the original pixels.
    EncodeCrops(screen, bitmap, width, height, crops, quality, detail);
    const HBITMAP view = ComposeBitmap(
        screen, bitmap, view_width, view_height,
        {{RECT{0, 0, width, height}, RECT{0, 0, view_width, view_height}}});
    ok = view && EncodeJpeg(view, quality, jpeg);
    if (view) {
      DeleteObject(view);
    }
  } else if (ok) {
    ok = EncodeJpeg(bitmap, quality, jpeg);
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

  *out_width = view_width;
  *out_height = view_height;
  return ok;
}

void DesktopBridge::SetPetMode(bool enabled, int width, int height,
                               const RECT& figure, bool see_through) {
  const bool visible = IsWindowVisible(window_) != FALSE;
  if (enabled) {
    SetFullscreen(false);
    pet_size_ = SIZE{width, height};
    pet_figure_ = figure;
    const bool entering = !pet_mode_;
    if (entering) {
      saved_placement_.length = sizeof(saved_placement_);
      GetWindowPlacement(window_, &saved_placement_);
      saved_style_ = GetWindowLongPtr(window_, GWL_STYLE);
      saved_ex_style_ = GetWindowLongPtr(window_, GWL_EXSTYLE);
      if (!pet_foot_known_ && !window_state::LoadPet(&pet_foot_)) {
        ResetPetPosition();
      }
      pet_foot_known_ = true;
    }
    if (!entering && see_through == see_through_) {
      PlacePet(0);
      return;
    }
    SetClickThrough(false);
    // The taskbar only re-reads the tool-window style of a hidden window.
    if (visible) {
      ShowWindow(window_, SW_HIDE);
    }
    pet_mode_ = true;
    SetWindowLongPtr(window_, GWL_STYLE, WS_POPUP | WS_CLIPCHILDREN);
    SetWindowLongPtr(window_, GWL_EXSTYLE,
                     (saved_ex_style_ & ~static_cast<LONG_PTR>(WS_EX_APPWINDOW)) |
                         WS_EX_TOOLWINDOW | WS_EX_TOPMOST);
    PlacePet(SWP_FRAMECHANGED);
    // DWMWCP_DONOTROUND / DWMWCP_ROUND
    const int corner = see_through ? 1 : 2;
    DwmSetWindowAttribute(window_, DWMWA_WINDOW_CORNER_PREFERENCE, &corner,
                          sizeof(corner));
    SetSeeThrough(see_through);
    if (visible) {
      ShowWindow(window_, SW_SHOWNOACTIVATE);
    }
  } else if (pet_mode_) {
    pet_dragging_ = false;
    SetHitRegions({});
    if (visible) {
      ShowWindow(window_, SW_HIDE);
    }
    SetSeeThrough(false);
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

void DesktopBridge::PlacePet(UINT flags) {
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  // One pixel up: standing on the lower edge is still on that monitor.
  const HMONITOR handle = MonitorFromPoint(
      POINT{pet_foot_.x, pet_foot_.y - 1}, MONITOR_DEFAULTTONEAREST);
  GetMonitorInfo(handle, &monitor);
  const int dpi = static_cast<int>(GetDpiForWindow(window_));
  const auto scaled = [dpi](LONG value) { return MulDiv(value, dpi, 96); };
  const RECT figure{scaled(pet_figure_.left), scaled(pet_figure_.top),
                    scaled(pet_figure_.right), scaled(pet_figure_.bottom)};
  const LONG half = (figure.right - figure.left) / 2;
  const LONG tall = figure.bottom - figure.top;
  const RECT& area = monitor.rcWork;
  POINT foot = pet_foot_;
  foot.x = std::max(area.left + half, std::min(area.right - half, foot.x));
  foot.y = std::min(area.bottom, std::max(area.top + tall, foot.y));
  if (!pet_dragging_) {
    pet_foot_ = foot;
  }
  const RECT window{foot.x - (figure.left + figure.right) / 2,
                    foot.y - figure.bottom,
                    foot.x - (figure.left + figure.right) / 2 +
                        scaled(pet_size_.cx),
                    foot.y - figure.bottom + scaled(pet_size_.cy)};
  SetWindowPos(window_, HWND_TOPMOST, window.left, window.top,
               window.right - window.left, window.bottom - window.top,
               SWP_NOACTIVATE | flags);
  // How much of the window lies off this screen, so that the speech bubble and
  // the buttons can be moved to the part that shows.
  EncodableList hidden;
  for (const LONG pixels :
       {area.left - window.left, area.top - window.top,
        window.right - area.right, window.bottom - area.bottom}) {
    hidden.push_back(EncodableValue(
        static_cast<int>(MulDiv(std::max(0L, pixels), 96, dpi))));
  }
  Invoke("onPetPlaced", EncodableValue(std::move(hidden)));
}

void DesktopBridge::DragPet(const std::string& phase) {
  POINT cursor{};
  if (!pet_mode_ || !GetCursorPos(&cursor)) {
    return;
  }
  if (phase == "start") {
    pet_dragging_ = true;
    pet_drag_offset_ =
        POINT{pet_foot_.x - cursor.x, pet_foot_.y - cursor.y};
    return;
  }
  if (!pet_dragging_) {
    return;
  }
  pet_foot_ =
      POINT{cursor.x + pet_drag_offset_.x, cursor.y + pet_drag_offset_.y};
  if (phase == "end") {
    pet_dragging_ = false;
  }
  PlacePet(0);
  if (!pet_dragging_) {
    window_state::SavePet(pet_foot_);
  }
}

void DesktopBridge::ResetPetPosition() {
  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  GetMonitorInfo(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST),
                 &monitor);
  const int margin =
      MulDiv(120, static_cast<int>(GetDpiForWindow(window_)), 96);
  pet_foot_ = POINT{monitor.rcWork.right - margin, monitor.rcWork.bottom};
  if (pet_mode_) {
    PlacePet(0);
    window_state::SavePet(pet_foot_);
  }
}

double DesktopBridge::PixelsPerCm() const {
  const double logical_dpi = GetDpiForWindow(window_);
  double raw = logical_dpi;
  // The monitor's own dots per inch, from its data sheet.
  using GetDpiForMonitorFn = HRESULT(WINAPI*)(HMONITOR, int, UINT*, UINT*);
  if (const HMODULE shcore = LoadLibraryW(L"Shcore.dll")) {
    const auto get_dpi = reinterpret_cast<GetDpiForMonitorFn>(
        GetProcAddress(shcore, "GetDpiForMonitor"));
    UINT x = 0;
    UINT y = 0;
    constexpr int kRawDpi = 2;  // MDT_RAW_DPI
    if (get_dpi &&
        SUCCEEDED(get_dpi(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST),
                          kRawDpi, &x, &y)) &&
        x >= 50 && x <= 500) {
      raw = x;
    }
    FreeLibrary(shcore);
  }
  return raw / 2.54 * 96.0 / logical_dpi;
}

void DesktopBridge::SetSeeThrough(bool enabled) {
  if (see_through_ == enabled) {
    return;
  }
  see_through_ = enabled;
  const MARGINS margins = enabled ? MARGINS{-1, -1, -1, -1} : MARGINS{0, 0, 0, 0};
  DwmExtendFrameIntoClientArea(window_, &margins);
  SetAccent(window_, enabled ? kAccentTransparentGradient : kAccentDisabled);
  // DWMWA_COLOR_NONE / DWMWA_COLOR_DEFAULT
  const COLORREF border = enabled ? 0xFFFFFFFE : 0xFFFFFFFF;
  DwmSetWindowAttribute(window_, DWMWA_BORDER_COLOR, &border, sizeof(border));
}

void DesktopBridge::SetHitRegions(std::vector<RECT> regions) {
  hit_regions_ = std::move(regions);
  if (pet_mode_ && see_through_ && !hit_regions_.empty()) {
    SetTimer(window_, kPetCursorTimerId, 40, nullptr);
    PollPetCursor();
    return;
  }
  KillTimer(window_, kPetCursorTimerId);
  SetClickThrough(false);
  pet_hover_ = false;
}

void DesktopBridge::PollPetCursor() {
  if (!IsWindowVisible(window_)) {
    return;
  }
  // Never change under a pressed button: she is being dragged or patted.
  if (menu_open_ || pet_dragging_ || (GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0 ||
      (GetAsyncKeyState(VK_RBUTTON) & 0x8000) != 0) {
    return;
  }
  POINT cursor{};
  if (!GetCursorPos(&cursor)) {
    return;
  }
  // The taskbar and the tray flyout come first, even where she stands on them.
  const bool taskbar = TaskbarAt(cursor);
  ScreenToClient(window_, &cursor);
  const bool inside =
      !taskbar &&
      std::any_of(hit_regions_.begin(), hit_regions_.end(),
                  [&](const RECT& rect) { return PtInRect(&rect, cursor); });
  SetClickThrough(!inside);
  if (inside != pet_hover_) {
    pet_hover_ = inside;
    Invoke("onPetHover", EncodableValue(inside));
  }
}

void DesktopBridge::SetClickThrough(bool enabled) {
  if (click_through_ == enabled) {
    return;
  }
  click_through_ = enabled;
  LONG_PTR style = GetWindowLongPtr(window_, GWL_EXSTYLE);
  constexpr LONG_PTR kFlags = WS_EX_TRANSPARENT | WS_EX_LAYERED;
  style = enabled ? style | kFlags : style & ~kFlags;
  SetWindowLongPtr(window_, GWL_EXSTYLE, style);
}

void DesktopBridge::SetFullscreen(bool enabled) {
  if (enabled == fullscreen_ || (enabled && pet_mode_)) {
    return;
  }
  if (enabled) {
    MONITORINFO monitor{};
    monitor.cbSize = sizeof(monitor);
    windowed_placement_.length = sizeof(windowed_placement_);
    if (!GetWindowPlacement(window_, &windowed_placement_) ||
        !GetMonitorInfo(MonitorFromWindow(window_, MONITOR_DEFAULTTONEAREST),
                        &monitor)) {
      return;
    }
    fullscreen_ = true;
    windowed_style_ = GetWindowLongPtr(window_, GWL_STYLE);
    SetWindowLongPtr(window_, GWL_STYLE,
                     windowed_style_ &
                         ~static_cast<LONG_PTR>(WS_OVERLAPPEDWINDOW |
                                                WS_MAXIMIZE));
    const RECT& area = monitor.rcMonitor;
    SetWindowPos(window_, HWND_TOP, area.left, area.top,
                 area.right - area.left, area.bottom - area.top,
                 SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
    return;
  }
  fullscreen_ = false;
  // Keep the window shown or hidden as it is now; the placement brings back
  // the maximized state.
  const bool visible = IsWindowVisible(window_) != FALSE;
  SetWindowLongPtr(window_, GWL_STYLE,
                   (windowed_style_ &
                    ~static_cast<LONG_PTR>(WS_MAXIMIZE | WS_VISIBLE)) |
                       (visible ? WS_VISIBLE : 0));
  if (!visible) {
    windowed_placement_.showCmd = SW_HIDE;
  } else if (windowed_placement_.showCmd == SW_SHOWMINIMIZED) {
    windowed_placement_.showCmd = SW_SHOWNORMAL;
  }
  SetWindowPlacement(window_, &windowed_placement_);
  SetWindowPos(window_, nullptr, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER |
                   SWP_FRAMECHANGED | SWP_NOACTIVATE);
}

void DesktopBridge::PollCovered() {
  // Hidden and minimized are known to Dart already.
  bool covered = false;
  if (IsWindowVisible(window_) && !IsIconic(window_) && !pet_mode_) {
    LONGLONG shown = 0;
    if (!IsCloaked(window_)) {
      for (const RECT& rect : OwnVisibleRects()) {
        shown += static_cast<LONGLONG>(rect.right - rect.left) *
                 (rect.bottom - rect.top);
      }
    }
    // A sliver along an edge does not show her.
    RECT own{};
    covered = VisibleBounds(window_, &own) &&
              shown * 50 < static_cast<LONGLONG>(own.right - own.left) *
                               (own.bottom - own.top);
  }
  if (covered != covered_) {
    covered_ = covered;
    Invoke("onWindowCovered", EncodableValue(covered));
  }
}

void DesktopBridge::SaveWindowState() {
  WINDOWPLACEMENT placement =
      pet_mode_ ? saved_placement_ : windowed_placement_;
  if (!pet_mode_ && !fullscreen_) {
    placement.length = sizeof(placement);
    if (!GetWindowPlacement(window_, &placement)) {
      return;
    }
  }
  window_state::Placement state;
  state.maximized = placement.showCmd == SW_SHOWMAXIMIZED ||
                    (placement.showCmd == SW_SHOWMINIMIZED &&
                     (placement.flags & WPF_RESTORETOMAXIMIZED) != 0);
  // rcNormalPosition counts from the work area, not from the screen corner.
  state.rect = placement.rcNormalPosition;
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  if (GetMonitorInfo(MonitorFromRect(&state.rect, MONITOR_DEFAULTTONEAREST),
                     &info)) {
    OffsetRect(&state.rect, info.rcWork.left - info.rcMonitor.left,
               info.rcWork.top - info.rcMonitor.top);
  }
  window_state::SaveMain(state);
}

void DesktopBridge::SetWindowVisible(bool visible) {
  if (visible) {
    if (IsIconic(window_)) {
      // Restores the maximized state too, unlike SW_SHOWNOACTIVATE.
      ShowWindow(window_, SW_RESTORE);
    } else if (!IsWindowVisible(window_)) {
      ShowWindow(window_, SW_SHOWNA);
    }
    if (bring_to_front_) {
      SetForegroundWindow(window_);
    }
    bring_to_front_ = false;
    PollCovered();
  } else {
    bring_to_front_ = false;
    ShowWindow(window_, SW_HIDE);
  }
}

LRESULT CALLBACK DesktopBridge::TrayWindowProc(HWND hwnd,
                                               UINT message,
                                               WPARAM wparam,
                                               LPARAM lparam) {
  if (message == WM_NCCREATE) {
    SetWindowLongPtr(
        hwnd, GWLP_USERDATA,
        reinterpret_cast<LONG_PTR>(
            reinterpret_cast<CREATESTRUCT*>(lparam)->lpCreateParams));
    return DefWindowProc(hwnd, message, wparam, lparam);
  }
  auto* bridge =
      reinterpret_cast<DesktopBridge*>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
  if (!bridge) {
    return DefWindowProc(hwnd, message, wparam, lparam);
  }
  if (message == kTrayMessage) {
    const UINT event = LOWORD(lparam);
    if (event == NIN_SELECT || event == NIN_KEYSELECT) {
      bridge->bring_to_front_ = true;
      bridge->Invoke("onTrayCommand", EncodableValue(std::string("click")));
    } else if (event == WM_CONTEXTMENU) {
      bridge->ShowTrayMenu();
    }
    return 0;
  }
  if (message == kShowMenuMessage) {
    bridge->ShowTrayMenu();
    return 0;
  }
  if (bridge->taskbar_created_message_ != 0 &&
      message == bridge->taskbar_created_message_ && bridge->tray_added_) {
    // Explorer restarted: the icon has to be registered again.
    bridge->AddTrayIcon();
  }
  return DefWindowProc(hwnd, message, wparam, lparam);
}

void DesktopBridge::AddTrayIcon() {
  tray_added_ = Shell_NotifyIconW(NIM_ADD, &tray_data_) != FALSE;
  if (tray_added_) {
    tray_data_.uVersion = NOTIFYICON_VERSION_4;
    Shell_NotifyIconW(NIM_SETVERSION, &tray_data_);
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
  tray_data_.hWnd = tray_window_;
  tray_data_.uID = 1;
  tray_data_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP | NIF_SHOWTIP;
  tray_data_.uCallbackMessage = kTrayMessage;
  tray_data_.hIcon =
      LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcsncpy_s(tray_data_.szTip, tooltip.c_str(), _TRUNCATE);
  if (!tray_added_ || !Shell_NotifyIconW(NIM_MODIFY, &tray_data_)) {
    AddTrayIcon();
  }
}

void DesktopBridge::ShowTrayMenu() {
  if (menu_open_) {
    // Clicked again while the menu is up: close it and open it at the new
    // place. A second menu inside the first one would just not appear.
    menu_again_ = true;
    EndMenu();
    return;
  }
  menu_open_ = true;
  std::string chosen;
  do {
    menu_again_ = false;
    chosen = TrackTrayMenu();
  } while (menu_again_);
  menu_open_ = false;
  if (!chosen.empty()) {
    bring_to_front_ = chosen == "toggle";
    Invoke("onTrayCommand", EncodableValue(chosen));
  }
}

std::string DesktopBridge::TrackTrayMenu() {
  // A copy: the list may be replaced while the menu is open.
  const std::vector<TrayItem> items = tray_items_;
  if (items.empty()) {
    return std::string();
  }
  const HMENU menu = CreatePopupMenu();
  if (!menu) {
    return std::string();
  }
  HMENU submenu = nullptr;
  std::wstring group;
  for (size_t i = 0; i < items.size(); ++i) {
    const TrayItem& item = items[i];
    HMENU target = menu;
    if (!item.group.empty()) {
      if (item.group != group) {
        submenu = CreatePopupMenu();
        AppendMenuW(menu, MF_POPUP, reinterpret_cast<UINT_PTR>(submenu),
                    item.group.c_str());
      }
      target = submenu;
    }
    group = item.group;
    if (item.label == L"-") {
      AppendMenuW(target, MF_SEPARATOR, 0, nullptr);
    } else {
      AppendMenuW(target,
                  MF_STRING | (item.checked ? MF_CHECKED : MF_UNCHECKED),
                  kTrayMenuBaseId + static_cast<UINT>(i), item.label.c_str());
    }
  }
  UINT command = 0;
  for (int attempt = 0; attempt < 2 && command == 0; ++attempt) {
    POINT cursor{};
    GetCursorPos(&cursor);
    // Required so the menu closes when the user clicks elsewhere.
    SetForegroundWindow(tray_window_);
    const ULONGLONG opened = GetTickCount64();
    command = static_cast<UINT>(TrackPopupMenuEx(
        menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY, cursor.x,
        cursor.y, tray_window_, nullptr));
    // Nobody closes a menu this fast: the flyout with the tray icons took the
    // focus back while it was going away. Open it once more.
    if (menu_again_ || GetTickCount64() - opened > 120) {
      break;
    }
  }
  DestroyMenu(menu);  // takes the submenus with it
  PostMessage(tray_window_, WM_NULL, 0, 0);
  if (command < kTrayMenuBaseId || command >= kTrayMenuBaseId + items.size()) {
    return std::string();
  }
  return items[command - kTrayMenuBaseId].id;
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
  // A Ctrl that is already down now does not start talking.
  left_ctrl_since_ = 0;
  left_ctrl_spoiled_ = (GetAsyncKeyState(VK_LCONTROL) & 0x8000) != 0;
  if (ptt_key_ != 0) {
    SetTimer(window_, kPttTimerId, 30, nullptr);
  }
}

void DesktopBridge::PollPushToTalkKey() {
  if (ptt_key_ == 0) {
    return;
  }
  bool down = (GetAsyncKeyState(ptt_key_) & 0x8000) != 0;
  if (ptt_key_ == VK_CONTROL) {
    down = (GetAsyncKeyState(VK_RCONTROL) & 0x8000) != 0;
    if ((GetAsyncKeyState(VK_LCONTROL) & 0x8000) == 0) {
      left_ctrl_since_ = 0;
      left_ctrl_spoiled_ = false;
    } else {
      const ULONGLONG now = GetTickCount64();
      if (left_ctrl_since_ == 0) {
        left_ctrl_since_ = now;
      }
      if (!left_ctrl_spoiled_ && AnotherKeyDown()) {
        // Ctrl+C and the like: not talking after all.
        left_ctrl_spoiled_ = true;
        if (ptt_down_ && !down) {
          ptt_down_ = false;
          Invoke("onPttCancel", EncodableValue(true));
        }
      }
      down = down || (!left_ctrl_spoiled_ &&
                      now - left_ctrl_since_ >= kLeftCtrlHoldMs);
    }
  }
  if (down != ptt_down_) {
    ptt_down_ = down;
    Invoke("onPttKey", EncodableValue(down));
  }
}

namespace {

// The endpoint id behind a waveIn index. Indexes move when a device is plugged
// in or out, the id does not.
std::wstring WaveInEndpointId(UINT index) {
  const auto handle = reinterpret_cast<HWAVEIN>(static_cast<UINT_PTR>(index));
  size_t bytes = 0;
  if (waveInMessage(handle, DRV_QUERYFUNCTIONINSTANCEIDSIZE,
                    reinterpret_cast<DWORD_PTR>(&bytes),
                    0) != MMSYSERR_NOERROR ||
      bytes < sizeof(wchar_t)) {
    return std::wstring();
  }
  std::wstring id(bytes / sizeof(wchar_t), L'\0');
  if (waveInMessage(handle, DRV_QUERYFUNCTIONINSTANCEID,
                    reinterpret_cast<DWORD_PTR>(id.data()),
                    bytes) != MMSYSERR_NOERROR) {
    return std::wstring();
  }
  id.resize(wcslen(id.c_str()));
  return id;
}

}  // namespace

EncodableList DesktopBridge::MicDevices() {
  EncodableList devices;
  Microsoft::WRL::ComPtr<IMMDeviceEnumerator> enumerator;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr,
                              CLSCTX_ALL, IID_PPV_ARGS(&enumerator)))) {
    return devices;
  }
  std::wstring default_id;
  Microsoft::WRL::ComPtr<IMMDevice> preferred;
  if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(eCapture, eConsole,
                                                    &preferred))) {
    wchar_t* id = nullptr;
    if (SUCCEEDED(preferred->GetId(&id))) {
      default_id = id;
      CoTaskMemFree(id);
    }
  }
  const UINT count = waveInGetNumDevs();
  for (UINT i = 0; i < count; ++i) {
    const std::wstring id = WaveInEndpointId(i);
    Microsoft::WRL::ComPtr<IMMDevice> device;
    if (id.empty() || FAILED(enumerator->GetDevice(id.c_str(), &device))) {
      continue;
    }
    std::wstring name;
    Microsoft::WRL::ComPtr<IPropertyStore> properties;
    if (SUCCEEDED(device->OpenPropertyStore(STGM_READ, &properties))) {
      PROPVARIANT value;
      PropVariantInit(&value);
      if (SUCCEEDED(properties->GetValue(PKEY_Device_FriendlyName, &value)) &&
          value.vt == VT_LPWSTR && value.pwszVal) {
        name = value.pwszVal;
      }
      PropVariantClear(&value);
    }
    BOOL muted = FALSE;
    float volume = 1.0f;
    Microsoft::WRL::ComPtr<IAudioEndpointVolume> endpoint;
    if (SUCCEEDED(device->Activate(
            __uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
            reinterpret_cast<void**>(endpoint.GetAddressOf())))) {
      endpoint->GetMute(&muted);
      endpoint->GetMasterVolumeLevelScalar(&volume);
    }
    EncodableMap entry;
    entry[EncodableValue("id")] = EncodableValue(Utf8FromUtf16(id.c_str()));
    entry[EncodableValue("name")] = EncodableValue(Utf8FromUtf16(name.c_str()));
    entry[EncodableValue("isDefault")] = EncodableValue(id == default_id);
    entry[EncodableValue("muted")] = EncodableValue(muted != FALSE);
    entry[EncodableValue("volume")] =
        EncodableValue(static_cast<double>(volume));
    devices.push_back(EncodableValue(std::move(entry)));
  }
  return devices;
}

bool DesktopBridge::MicStart(const std::wstring& device) {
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
  UINT index = WAVE_MAPPER;
  if (!device.empty()) {
    const UINT count = waveInGetNumDevs();
    for (UINT i = 0; i < count; ++i) {
      if (WaveInEndpointId(i) == device) {
        index = i;
        break;
      }
    }
  }
  const auto open = [&](UINT target) {
    return waveInOpen(&wave_in_, target, &format,
                      reinterpret_cast<DWORD_PTR>(window_), 0,
                      CALLBACK_WINDOW) == MMSYSERR_NOERROR;
  };
  // The chosen one is there but will not open: better the default than nothing.
  if (!open(index) && (index == WAVE_MAPPER || !open(WAVE_MAPPER))) {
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
  std::vector<uint8_t> chunk;
  if (header->dwBytesRecorded > 0) {
    const auto* begin = reinterpret_cast<const uint8_t*>(header->lpData);
    chunk.assign(begin, begin + header->dwBytesRecorded);
  }
  // Re-queue Win32 waveIn buffer before dispatching IPC to Dart so zero audio frames drop.
  waveInAddBuffer(wave_in_, header, sizeof(WAVEHDR));
  if (!chunk.empty()) {
    Invoke("onMicChunk", EncodableValue(std::move(chunk)));
  }
}

std::optional<LRESULT> DesktopBridge::HandleMessage(HWND hwnd,
                                                    UINT message,
                                                    WPARAM wparam,
                                                    LPARAM lparam) {
  if (hwnd != window_) {
    return std::nullopt;
  }
  if (message == window_state::ShowMessage()) {
    // The app was started a second time.
    Invoke("onTrayCommand", EncodableValue(std::string("show")));
    SetWindowVisible(true);
    SetForegroundWindow(window_);
    return 0;
  }
  if (message == WM_CLOSE) {
    SaveWindowState();
    if (close_to_tray_ && !quitting_ && tray_added_) {
      ShowWindow(window_, SW_HIDE);
      Invoke("onTrayCommand", EncodableValue(std::string("closed")));
      return 0;
    }
    return std::nullopt;
  }
  if (message == WM_TIMER && wparam == kCoveredTimerId) {
    PollCovered();
    return 0;
  }
  if (message == WM_ACTIVATE && LOWORD(wparam) != WA_INACTIVE && covered_) {
    // Coming to the front: draw again right away.
    covered_ = false;
    Invoke("onWindowCovered", EncodableValue(false));
  }
  if (message == WM_GETMINMAXINFO && !pet_mode_) {
    const int dpi = static_cast<int>(GetDpiForWindow(window_));
    auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
    info->ptMinTrackSize.x = MulDiv(kMinWidth, dpi, 96);
    info->ptMinTrackSize.y = MulDiv(kMinHeight, dpi, 96);
    return 0;
  }
  if (message == WM_TIMER && wparam == kPetCursorTimerId) {
    PollPetCursor();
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
  if (message == kAsyncResultMessage) {
    DrainAsyncResults();
    return 0;
  }
  return std::nullopt;
}

bool DesktopBridge::ProtectBytes(const std::vector<uint8_t>& plain,
                                 std::vector<uint8_t>* cipher) {
  if (plain.empty() || !cipher) {
    return false;
  }
  DATA_BLOB input{};
  input.pbData = const_cast<BYTE*>(plain.data());
  input.cbData = static_cast<DWORD>(plain.size());
  DATA_BLOB output{};
  if (!CryptProtectData(&input, L"AiGirlfriendHiveKey", nullptr, nullptr,
                        nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output)) {
    return false;
  }
  cipher->assign(output.pbData, output.pbData + output.cbData);
  LocalFree(output.pbData);
  return true;
}

bool DesktopBridge::UnprotectBytes(const std::vector<uint8_t>& cipher,
                                   std::vector<uint8_t>* plain) {
  if (cipher.empty() || !plain) {
    return false;
  }
  DATA_BLOB input{};
  input.pbData = const_cast<BYTE*>(cipher.data());
  input.cbData = static_cast<DWORD>(cipher.size());
  DATA_BLOB output{};
  if (!CryptUnprotectData(&input, nullptr, nullptr, nullptr, nullptr,
                          CRYPTPROTECT_UI_FORBIDDEN, &output)) {
    return false;
  }
  plain->assign(output.pbData, output.pbData + output.cbData);
  SecureZeroMemory(output.pbData, output.cbData);
  LocalFree(output.pbData);
  return true;
}

namespace {

// Converts a semicolon-delimited filter like "VRM (*.vrm)|*.vrm|All|*.*" into
// a double-null-terminated Win32 OPENFILENAME filter buffer.
std::wstring BuildDialogFilter(const std::wstring& spec) {
  if (spec.empty()) {
    std::wstring fallback = L"All Files (*.*)";
    fallback.push_back(L'\0');
    fallback += L"*.*";
    fallback.push_back(L'\0');
    fallback.push_back(L'\0');
    return fallback;
  }
  std::wstring out;
  for (wchar_t ch : spec) {
    out.push_back(ch == L'|' ? L'\0' : ch);
  }
  out.push_back(L'\0');
  out.push_back(L'\0');
  return out;
}

}  // namespace

std::optional<std::string> DesktopBridge::PickFile(
    const std::wstring& title,
    const std::wstring& filter_spec) {
  wchar_t buffer[4096] = L"";
  const std::wstring filter = BuildDialogFilter(filter_spec);
  OPENFILENAMEW ofn{};
  ofn.lStructSize = sizeof(ofn);
  ofn.hwndOwner = window_;
  ofn.lpstrFilter = filter.c_str();
  ofn.nFilterIndex = 1;
  ofn.lpstrFile = buffer;
  ofn.nMaxFile = static_cast<DWORD>(sizeof(buffer) / sizeof(buffer[0]));
  ofn.lpstrTitle = title.empty() ? nullptr : title.c_str();
  ofn.Flags = OFN_PATHMUSTEXIST | OFN_FILEMUSTEXIST | OFN_NOCHANGEDIR;
  if (!GetOpenFileNameW(&ofn)) {
    return std::nullopt;
  }
  return Utf8FromUtf16(buffer);
}

std::optional<std::string> DesktopBridge::SaveFile(
    const std::wstring& title,
    const std::wstring& default_name,
    const std::wstring& filter_spec) {
  wchar_t buffer[4096] = L"";
  if (!default_name.empty()) {
    wcsncpy_s(buffer, default_name.c_str(), _TRUNCATE);
  }
  const std::wstring filter = BuildDialogFilter(filter_spec);
  OPENFILENAMEW ofn{};
  ofn.lStructSize = sizeof(ofn);
  ofn.hwndOwner = window_;
  ofn.lpstrFilter = filter.c_str();
  ofn.nFilterIndex = 1;
  ofn.lpstrFile = buffer;
  ofn.nMaxFile = static_cast<DWORD>(sizeof(buffer) / sizeof(buffer[0]));
  ofn.lpstrTitle = title.empty() ? nullptr : title.c_str();
  ofn.Flags = OFN_OVERWRITEPROMPT | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
  if (!GetSaveFileNameW(&ofn)) {
    return std::nullopt;
  }
  return Utf8FromUtf16(buffer);
}

bool DesktopBridge::ReadClipboardImageJpeg(int max_width,
                                           int quality,
                                           std::vector<uint8_t>* jpeg) {
  if (!jpeg || !IsClipboardFormatAvailable(CF_DIB) || !OpenClipboard(window_)) {
    return false;
  }
  bool ok = false;
  HANDLE handle = GetClipboardData(CF_DIB);
  if (handle) {
    const void* raw = GlobalLock(handle);
    if (raw) {
      const auto* bmi = static_cast<const BITMAPINFO*>(raw);
      const int src_w = bmi->bmiHeader.biWidth;
      const int src_h = std::abs(bmi->bmiHeader.biHeight);
      if (src_w > 0 && src_h > 0 && bmi->bmiHeader.biSize >= sizeof(BITMAPINFOHEADER)) {
        const BYTE* base = static_cast<const BYTE*>(raw);
        DWORD palette_bytes = 0;
        if (bmi->bmiHeader.biBitCount <= 8) {
          const DWORD colors = bmi->bmiHeader.biClrUsed != 0
                                   ? bmi->bmiHeader.biClrUsed
                                   : (1u << bmi->bmiHeader.biBitCount);
          palette_bytes = colors * sizeof(RGBQUAD);
        } else if (bmi->bmiHeader.biCompression == BI_BITFIELDS) {
          palette_bytes = 3 * sizeof(DWORD);
        }
        const void* bits = base + bmi->bmiHeader.biSize + palette_bytes;
        const int dst_w = std::min(src_w, max_width);
        const int dst_h = std::max(1, MulDiv(src_h, dst_w, src_w));

        const HDC screen = GetDC(nullptr);
        if (screen) {
          const HDC mem_dc = CreateCompatibleDC(screen);
          const HBITMAP bmp = CreateCompatibleBitmap(screen, dst_w, dst_h);
          if (mem_dc && bmp) {
            const HGDIOBJ prev = SelectObject(mem_dc, bmp);
            SetStretchBltMode(mem_dc, HALFTONE);
            SetBrushOrgEx(mem_dc, 0, 0, nullptr);
            const bool stretched = StretchDIBits(
                mem_dc, 0, 0, dst_w, dst_h, 0, 0, src_w, src_h, bits, bmi,
                DIB_RGB_COLORS, SRCCOPY) > 0;
            SelectObject(mem_dc, prev);
            if (stretched) {
              CLSID encoder{};
              IStream* stream = nullptr;
              if (FindJpegEncoder(&encoder) &&
                  SUCCEEDED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) &&
                  stream) {
                Gdiplus::Bitmap gdip_bmp(bmp, nullptr);
                ULONG q = static_cast<ULONG>(quality);
                Gdiplus::EncoderParameters params{};
                params.Count = 1;
                params.Parameter[0].Guid = Gdiplus::EncoderQuality;
                params.Parameter[0].Type = Gdiplus::EncoderParameterValueTypeLong;
                params.Parameter[0].NumberOfValues = 1;
                params.Parameter[0].Value = &q;
                if (gdip_bmp.Save(stream, &encoder, &params) == Gdiplus::Ok) {
                  STATSTG stat{};
                  HGLOBAL global = nullptr;
                  if (SUCCEEDED(stream->Stat(&stat, STATFLAG_NONAME)) &&
                      SUCCEEDED(GetHGlobalFromStream(stream, &global)) &&
                      global) {
                    const size_t size = static_cast<size_t>(stat.cbSize.QuadPart);
                    if (const void* out_ptr = GlobalLock(global)) {
                      const auto* out_bytes = static_cast<const uint8_t*>(out_ptr);
                      jpeg->assign(out_bytes, out_bytes + size);
                      GlobalUnlock(global);
                      ok = size > 0;
                    }
                  }
                }
                stream->Release();
              }
            }
          }
          if (bmp) DeleteObject(bmp);
          if (mem_dc) DeleteDC(mem_dc);
          ReleaseDC(nullptr, screen);
        }
      }
      GlobalUnlock(handle);
    }
  }
  CloseClipboard();
  return ok;
}

bool DesktopBridge::CaptureMonitorBgra(HMONITOR monitor,
                                       bool mask_self,
                                       std::vector<uint8_t>* bgra,
                                       int* out_width,
                                       int* out_height) {
  if (!bgra || !out_width || !out_height) {
    return false;
  }
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  if (!GetMonitorInfo(monitor, &info)) {
    return false;
  }
  const int mon_w = info.rcMonitor.right - info.rcMonitor.left;
  const int mon_h = info.rcMonitor.bottom - info.rcMonitor.top;
  if (mon_w <= 0 || mon_h <= 0) {
    return false;
  }

  bool captured = false;
  int width = mon_w;
  int height = mon_h;

  // Prefer DXGI Desktop Duplication (captures DirectX fullscreen games like Apex
  // with zero process access / 100% EAC safe).
  if (InitDxgiForMonitor(monitor)) {
    IDXGIResource* resource = nullptr;
    DXGI_OUTDUPL_FRAME_INFO frame_info{};
    HRESULT hr = dxgi_dupl_->AcquireNextFrame(25, &frame_info, &resource);
    if (SUCCEEDED(hr) && resource) {
      ID3D11Texture2D* frame_tex = nullptr;
      if (SUCCEEDED(resource->QueryInterface(__uuidof(ID3D11Texture2D),
                                             reinterpret_cast<void**>(&frame_tex))) &&
          frame_tex) {
        dxgi_context_->CopyResource(dxgi_staging_, frame_tex);
        dxgi_has_frame_ = true;
        frame_tex->Release();
      }
      resource->Release();
      dxgi_dupl_->ReleaseFrame();
    } else if (hr == DXGI_ERROR_ACCESS_LOST || hr == DXGI_ERROR_INVALID_CALL) {
      ReleaseDxgi();
    }

    if (dxgi_staging_ && dxgi_has_frame_) {
      D3D11_MAPPED_SUBRESOURCE mapped{};
      if (SUCCEEDED(dxgi_context_->Map(dxgi_staging_, 0, D3D11_MAP_READ, 0,
                                       &mapped)) &&
          mapped.pData) {
        width = dxgi_width_;
        height = dxgi_height_;
        const size_t row_bytes = static_cast<size_t>(width) * 4;
        bgra->resize(row_bytes * static_cast<size_t>(height));
        const auto* src = static_cast<const uint8_t*>(mapped.pData);
        for (int y = 0; y < height; ++y) {
          std::memcpy(bgra->data() + static_cast<size_t>(y) * row_bytes,
                      src + static_cast<size_t>(y) * mapped.RowPitch,
                      row_bytes);
        }
        dxgi_context_->Unmap(dxgi_staging_, 0);
        captured = true;
      }
    }
  }

  // Fallback to GDI BitBlt when DXGI hasn't seen a first dirty frame yet.
  if (!captured) {
    const HDC screen = GetDC(nullptr);
    if (screen) {
      const HDC mem_dc = CreateCompatibleDC(screen);
      const HBITMAP bmp = CreateCompatibleBitmap(screen, mon_w, mon_h);
      if (mem_dc && bmp) {
        const HGDIOBJ prev = SelectObject(mem_dc, bmp);
        if (BitBlt(mem_dc, 0, 0, mon_w, mon_h, screen, info.rcMonitor.left,
                   info.rcMonitor.top, SRCCOPY | CAPTUREBLT) != FALSE) {
          BITMAPINFO bmi{};
          bmi.bmiHeader.biSize = sizeof(bmi.bmiHeader);
          bmi.bmiHeader.biWidth = mon_w;
          bmi.bmiHeader.biHeight = -mon_h;
          bmi.bmiHeader.biPlanes = 1;
          bmi.bmiHeader.biBitCount = 32;
          bmi.bmiHeader.biCompression = BI_RGB;
          bgra->resize(static_cast<size_t>(mon_w) * mon_h * 4);
          if (GetDIBits(mem_dc, bmp, 0, static_cast<UINT>(mon_h), bgra->data(),
                        &bmi, DIB_RGB_COLORS) == mon_h) {
            width = mon_w;
            height = mon_h;
            captured = true;
          }
        }
        SelectObject(mem_dc, prev);
      }
      if (bmp) DeleteObject(bmp);
      if (mem_dc) DeleteDC(mem_dc);
      ReleaseDC(nullptr, screen);
    }
  }

  if (!captured) {
    bgra->clear();
    return false;
  }

  // Mask our own companion window so local OCR never reads our own UI text.
  if (mask_self) {
    for (const RECT& own : OwnVisibleRects()) {
      RECT overlap{};
      if (!IntersectRect(&overlap, &own, &info.rcMonitor)) {
        continue;
      }
      const int x0 = std::clamp(
          MulDiv(overlap.left - info.rcMonitor.left, width, mon_w), 0, width);
      const int y0 = std::clamp(
          MulDiv(overlap.top - info.rcMonitor.top, height, mon_h), 0, height);
      const int x1 = std::clamp(
          MulDiv(overlap.right - info.rcMonitor.left, width, mon_w), 0, width);
      const int y1 = std::clamp(
          MulDiv(overlap.bottom - info.rcMonitor.top, height, mon_h), 0, height);
      for (int y = y0; y < y1; ++y) {
        uint8_t* row =
            bgra->data() + (static_cast<size_t>(y) * width + x0) * 4;
        for (int x = x0; x < x1; ++x) {
          row[0] = 128;
          row[1] = 128;
          row[2] = 128;
          row[3] = 255;
          row += 4;
        }
      }
    }
  }

  *out_width = width;
  *out_height = height;
  return true;
}

void DesktopBridge::EnqueueAsyncResult(
    std::shared_ptr<flutter::MethodResult<EncodableValue>> result,
    EncodableValue value) {
  {
    std::lock_guard<std::mutex> lock(async_mutex_);
    async_results_.push({std::move(result), std::move(value)});
  }
  if (window_) {
    PostMessageW(window_, kAsyncResultMessage, 0, 0);
  }
}

void DesktopBridge::DrainAsyncResults() {
  std::queue<PendingAsyncResult> local;
  {
    std::lock_guard<std::mutex> lock(async_mutex_);
    std::swap(local, async_results_);
  }
  while (!local.empty()) {
    auto item = std::move(local.front());
    local.pop();
    if (item.result) {
      item.result->Success(std::move(item.value));
    }
  }
}

void DesktopBridge::HandleReadWorkContext(
    const EncodableMap* args,
    std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  if (!perception_) {
    result->Success(EncodableValue());
    return;
  }
  const bool allow_ocr = GetBool(args, "ocrFallback", true);
  const int max_chars = GetInt(args, "maxChars", 1400);

  const HWND target = WorkTargetWindow();
  std::string process;
  std::string title;
  if (target) {
    DWORD pid = 0;
    GetWindowThreadProcessId(target, &pid);
    process = Utf8FromUtf16(ProcessName(pid).c_str());
    wchar_t text[512] = L"";
    if (GetWindowTextW(target, text,
                       static_cast<int>(sizeof(text) / sizeof(text[0]))) > 0) {
      title = Utf8FromUtf16(text);
    }
  }

  WorkTextSnapshot snap = perception_->ReadWorkTextOnUiThread(
      window_, target, process, last_clipboard_seq_, max_chars);
  if (snap.clipboard_seq != 0) {
    last_clipboard_seq_ = snap.clipboard_seq;
  }

  const auto to_map = [snap, process, title](const std::string& ocr_text) {
    EncodableMap map;
    map[EncodableValue("process")] = EncodableValue(process);
    map[EncodableValue("title")] = EncodableValue(title);
    map[EncodableValue("url")] = EncodableValue(snap.url);
    map[EncodableValue("selectedText")] = EncodableValue(snap.selected_text);
    map[EncodableValue("focusedText")] = EncodableValue(snap.focused_text);
    map[EncodableValue("clipboardText")] = EncodableValue(snap.clipboard_text);
    map[EncodableValue("ocrText")] = EncodableValue(ocr_text);
    return map;
  };

  const size_t uia_chars =
      snap.selected_text.size() + snap.focused_text.size();
  const bool need_ocr = allow_ocr && target && uia_chars < 120;
  if (!need_ocr || work_ocr_busy_.exchange(true)) {
    result->Success(EncodableValue(to_map(std::string())));
    return;
  }

  // Only the window being worked in: other windows on the screen would fill
  // the text with things that have nothing to do with the question.
  const HMONITOR monitor = MonitorFromWindow(target, MONITOR_DEFAULTTOPRIMARY);
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  RECT bounds{};
  RECT area{};
  std::vector<uint8_t> screen;
  int w = 0;
  int h = 0;
  if (!GetMonitorInfo(monitor, &info) || !VisibleBounds(target, &bounds) ||
      !IntersectRect(&area, &bounds, &info.rcMonitor) ||
      !CaptureMonitorBgra(monitor, true, &screen, &w, &h)) {
    work_ocr_busy_ = false;
    result->Success(EncodableValue(to_map(std::string())));
    return;
  }
  const int mon_w = info.rcMonitor.right - info.rcMonitor.left;
  const int mon_h = info.rcMonitor.bottom - info.rcMonitor.top;
  const int x0 = std::clamp(
      MulDiv(area.left - info.rcMonitor.left, w, mon_w), 0, w);
  const int y0 = std::clamp(
      MulDiv(area.top - info.rcMonitor.top, h, mon_h), 0, h);
  const int crop_w =
      std::clamp(MulDiv(area.right - info.rcMonitor.left, w, mon_w), 0, w) - x0;
  const int crop_h =
      std::clamp(MulDiv(area.bottom - info.rcMonitor.top, h, mon_h), 0, h) - y0;
  auto shared_bgra = std::make_shared<std::vector<uint8_t>>();
  if (crop_w > 0 && crop_h > 0) {
    const size_t row = static_cast<size_t>(crop_w) * 4;
    shared_bgra->resize(row * static_cast<size_t>(crop_h));
    for (int y = 0; y < crop_h; ++y) {
      std::memcpy(shared_bgra->data() + static_cast<size_t>(y) * row,
                  screen.data() + (static_cast<size_t>(y0 + y) * w + x0) * 4,
                  row);
    }
  }

  auto shared_result =
      std::shared_ptr<flutter::MethodResult<EncodableValue>>(std::move(result));
  auto alive = alive_;
  perception_->PostWorkerTask([this, alive, shared_result, to_map, shared_bgra,
                               crop_w, crop_h]() mutable {
    std::string ocr_text;
    if (*alive && perception_) {
      ocr_text = perception_->RunOcrBgraOnWorker(shared_bgra->data(), crop_w,
                                                 crop_h, false, false);
    }
    work_ocr_busy_ = false;
    if (!*alive) {
      return;
    }
    EnqueueAsyncResult(shared_result, EncodableValue(to_map(ocr_text)));
  });
}

void DesktopBridge::HandleCaptureApexHud(
    const EncodableMap* args,
    std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  if (!perception_ || apex_hud_busy_.exchange(true)) {
    result->Success(EncodableValue());
    return;
  }
  const bool run_tr_ocr = GetBool(args, "runTopRightOcr", true);
  const bool run_ct_ocr = GetBool(args, "runCenterOcr", true);
  const bool force_ocr = GetBool(args, "forceOcr", false);

  const HWND foreground = GetForegroundWindow();
  const HMONITOR monitor = MonitorFromWindow(
      foreground ? foreground : window_, MONITOR_DEFAULTTOPRIMARY);
  std::vector<uint8_t> bgra;
  int w = 0;
  int h = 0;
  if (!CaptureMonitorBgra(monitor, false, &bgra, &w, &h)) {
    apex_hud_busy_ = false;
    result->Success(EncodableValue());
    return;
  }

  const uint64_t prev_tr = force_ocr ? 0 : last_apex_tr_hash_;
  const uint64_t prev_ct = force_ocr ? 0 : last_apex_ct_hash_;
  auto shared_result =
      std::shared_ptr<flutter::MethodResult<EncodableValue>>(std::move(result));
  auto alive = alive_;
  auto shared_bgra = std::make_shared<std::vector<uint8_t>>(std::move(bgra));
  perception_->PostWorkerTask([this, alive, shared_result, shared_bgra, w, h,
                               run_tr_ocr, run_ct_ocr, prev_tr,
                               prev_ct]() mutable {
    ApexHudAnalysis analysis;
    if (*alive && perception_) {
      analysis = perception_->AnalyzeApexHudOnWorker(
          *shared_bgra, w, h, run_tr_ocr, run_ct_ocr, prev_tr, prev_ct);
      if (analysis.top_right_hash != 0) {
        last_apex_tr_hash_ = analysis.top_right_hash;
      }
      if (analysis.center_hash != 0) {
        last_apex_ct_hash_ = analysis.center_hash;
      }
    }
    apex_hud_busy_ = false;
    if (!*alive) {
      return;
    }
    EncodableMap map;
    map[EncodableValue("hudDetected")] = EncodableValue(analysis.hud_detected);
    map[EncodableValue("viewportWidth")] =
        EncodableValue(analysis.viewport_width);
    map[EncodableValue("viewportHeight")] =
        EncodableValue(analysis.viewport_height);
    map[EncodableValue("hpPercent")] = EncodableValue(analysis.hp_percent);
    map[EncodableValue("shieldPercent")] =
        EncodableValue(analysis.shield_percent);
    map[EncodableValue("shieldTier")] = EncodableValue(analysis.shield_tier);
    map[EncodableValue("knocked")] = EncodableValue(analysis.knocked);
    map[EncodableValue("topRightOcr")] = EncodableValue(analysis.top_right_ocr);
    map[EncodableValue("centerOcr")] = EncodableValue(analysis.center_ocr);
    EnqueueAsyncResult(shared_result, EncodableValue(std::move(map)));
  });
}
