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
constexpr UINT kAsyncResultMessage = WM_APP + 0x52;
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
    : window_(window), perception_(std::make_unique<NativePerception>()) {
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
  *alive_ = false;
  channel_->SetMethodCallHandler(nullptr);
  perception_.reset();
  DrainAsyncResults();
  MicStop();
  ReleaseDxgi();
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
  } else {
    ok = false;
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
  if (message == kAsyncResultMessage) {
    DrainAsyncResults();
    return 0;
  }
  if (taskbar_created_message_ != 0 && message == taskbar_created_message_ &&
      tray_added_) {
    // Explorer restarted: the icon has to be registered again.
    tray_added_ = Shell_NotifyIconW(NIM_ADD, &tray_data_) != FALSE;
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
  if (mask_self && IsWindowVisible(window_) && !IsIconic(window_)) {
    RECT own{};
    RECT overlap{};
    if (GetWindowRect(window_, &own) &&
        IntersectRect(&overlap, &own, &info.rcMonitor)) {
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
  const std::string process_lower = GetString(args, "process");
  const bool allow_ocr = GetBool(args, "ocrFallback", true);
  const int max_chars = GetInt(args, "maxChars", 1400);

  WorkTextSnapshot snap = perception_->ReadWorkTextOnUiThread(
      window_, process_lower, last_clipboard_seq_, max_chars);
  if (snap.clipboard_seq != 0) {
    last_clipboard_seq_ = snap.clipboard_seq;
  }

  const size_t uia_chars =
      snap.selected_text.size() + snap.focused_text.size();
  const bool need_ocr = allow_ocr && uia_chars < 120;

  if (!need_ocr || work_ocr_busy_.exchange(true)) {
    EncodableMap map;
    map[EncodableValue("url")] = EncodableValue(snap.url);
    map[EncodableValue("selectedText")] = EncodableValue(snap.selected_text);
    map[EncodableValue("focusedText")] = EncodableValue(snap.focused_text);
    map[EncodableValue("clipboardText")] = EncodableValue(snap.clipboard_text);
    map[EncodableValue("ocrText")] = EncodableValue(std::string());
    result->Success(EncodableValue(std::move(map)));
    return;
  }

  const HWND foreground = GetForegroundWindow();
  const HMONITOR monitor = MonitorFromWindow(
      foreground ? foreground : window_, MONITOR_DEFAULTTOPRIMARY);
  std::vector<uint8_t> bgra;
  int w = 0;
  int h = 0;
  if (!CaptureMonitorBgra(monitor, true, &bgra, &w, &h)) {
    work_ocr_busy_ = false;
    EncodableMap map;
    map[EncodableValue("url")] = EncodableValue(snap.url);
    map[EncodableValue("selectedText")] = EncodableValue(snap.selected_text);
    map[EncodableValue("focusedText")] = EncodableValue(snap.focused_text);
    map[EncodableValue("clipboardText")] = EncodableValue(snap.clipboard_text);
    map[EncodableValue("ocrText")] = EncodableValue(std::string());
    result->Success(EncodableValue(std::move(map)));
    return;
  }

  auto shared_result =
      std::shared_ptr<flutter::MethodResult<EncodableValue>>(std::move(result));
  auto alive = alive_;
  auto shared_bgra = std::make_shared<std::vector<uint8_t>>(std::move(bgra));
  perception_->PostWorkerTask([this, alive, shared_result, snap, shared_bgra, w,
                               h]() mutable {
    std::string ocr_text;
    if (*alive && perception_) {
      ocr_text = perception_->RunOcrBgraOnWorker(shared_bgra->data(), w, h,
                                                 false, false);
    }
    work_ocr_busy_ = false;
    if (!*alive) {
      return;
    }
    EncodableMap map;
    map[EncodableValue("url")] = EncodableValue(snap.url);
    map[EncodableValue("selectedText")] = EncodableValue(snap.selected_text);
    map[EncodableValue("focusedText")] = EncodableValue(snap.focused_text);
    map[EncodableValue("clipboardText")] = EncodableValue(snap.clipboard_text);
    map[EncodableValue("ocrText")] = EncodableValue(ocr_text);
    EnqueueAsyncResult(shared_result, EncodableValue(std::move(map)));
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
