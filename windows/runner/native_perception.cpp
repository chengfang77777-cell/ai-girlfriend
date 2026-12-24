#include "native_perception.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstring>

#pragma warning(push, 3)
#include <UIAutomationClient.h>
#include <roapi.h>
#include <robuffer.h>
#include <windows.foundation.collections.h>
#include <windows.foundation.h>
#include <windows.globalization.h>
#include <windows.graphics.imaging.h>
#include <windows.media.ocr.h>
#include <windows.storage.streams.h>
#include <winstring.h>
#include <wrl/client.h>
#include <wrl/event.h>
#pragma warning(pop)

#include "utils.h"

namespace {

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;

namespace OcrAbi = ABI::Windows::Media::Ocr;
namespace ImagingAbi = ABI::Windows::Graphics::Imaging;
namespace StreamsAbi = ABI::Windows::Storage::Streams;
namespace GlobAbi = ABI::Windows::Globalization;
namespace FoundAbi = ABI::Windows::Foundation;
namespace CollAbi = ABI::Windows::Foundation::Collections;

bool IsBrowserProcess(const std::string& process_lower) {
  return process_lower == "chrome.exe" || process_lower == "msedge.exe" ||
         process_lower == "firefox.exe" || process_lower == "brave.exe" ||
         process_lower == "opera.exe" || process_lower == "360chrome.exe" ||
         process_lower == "qqbrowser.exe";
}

std::string CleanAndClipUtf8(const std::wstring& wide, size_t max_wchars) {
  if (wide.empty()) {
    return std::string();
  }
  std::wstring trimmed;
  trimmed.reserve(std::min(wide.size(), max_wchars));
  bool prev_space = false;
  int consecutive_newlines = 0;
  for (wchar_t ch : wide) {
    if (trimmed.size() >= max_wchars) {
      break;
    }
    if (ch == L'\r') {
      continue;
    }
    if (ch == L'\n') {
      if (consecutive_newlines < 2) {
        trimmed.push_back(L'\n');
        ++consecutive_newlines;
      }
      prev_space = false;
      continue;
    }
    consecutive_newlines = 0;
    if (ch == L' ' || ch == L'\t') {
      if (!prev_space && !trimmed.empty()) {
        trimmed.push_back(L' ');
      }
      prev_space = true;
      continue;
    }
    if (ch < 0x20) {
      continue;
    }
    prev_space = false;
    trimmed.push_back(ch);
  }
  while (!trimmed.empty() &&
         (trimmed.back() == L' ' || trimmed.back() == L'\n')) {
    trimmed.pop_back();
  }
  if (trimmed.empty()) {
    return std::string();
  }
  return Utf8FromUtf16(trimmed.c_str());
}

std::wstring BstrToWstring(BSTR bstr) {
  if (!bstr) {
    return std::wstring();
  }
  const UINT len = SysStringLen(bstr);
  return std::wstring(bstr, len);
}

bool LooksLikeUrl(const std::wstring& s) {
  if (s.size() < 4 || s.size() > 1024) {
    return false;
  }
  if (s.find(L' ') != std::wstring::npos || s.find(L'\n') != std::wstring::npos) {
    return false;
  }
  return s.find(L"://") != std::wstring::npos ||
         s.find(L'.') != std::wstring::npos ||
         s.rfind(L"localhost", 0) == 0;
}

std::string ExtractBrowserUrlBounded(IUIAutomation* uia, HWND foreground) {
  if (!uia || !foreground) {
    return std::string();
  }
  ComPtr<IUIAutomationElement> root;
  if (FAILED(uia->ElementFromHandle(foreground, &root)) || !root) {
    return std::string();
  }
  ComPtr<IUIAutomationTreeWalker> walker;
  if (FAILED(uia->get_ControlViewWalker(&walker)) || !walker) {
    return std::string();
  }

  // Breadth-first scan limited to top chrome depth (<= 6 levels, <= 120 nodes)
  // so huge web DOM subtrees are never traversed.
  struct Node {
    ComPtr<IUIAutomationElement> el;
    int depth;
  };
  std::queue<Node> bfs;
  bfs.push({root, 0});
  int visited = 0;

  while (!bfs.empty() && visited < 120) {
    Node cur = std::move(bfs.front());
    bfs.pop();
    ++visited;

    CONTROLTYPEID type = 0;
    if (SUCCEEDED(cur.el->get_CurrentControlType(&type))) {
      // Skip web document content subtrees entirely.
      if (type == UIA_DocumentControlTypeId && cur.depth > 0) {
        continue;
      }
      if (type == UIA_EditControlTypeId) {
        ComPtr<IUIAutomationValuePattern> val;
        if (SUCCEEDED(cur.el->GetCurrentPatternAs(
                UIA_ValuePatternId, IID_PPV_ARGS(&val))) &&
            val) {
          BSTR bstr = nullptr;
          if (SUCCEEDED(val->get_CurrentValue(&bstr)) && bstr) {
            std::wstring candidate = BstrToWstring(bstr);
            SysFreeString(bstr);
            if (LooksLikeUrl(candidate)) {
              return CleanAndClipUtf8(candidate, 240);
            }
          }
        }
      }
    }

    if (cur.depth >= 6) {
      continue;
    }
    ComPtr<IUIAutomationElement> child;
    if (FAILED(walker->GetFirstChildElement(cur.el.Get(), &child)) || !child) {
      continue;
    }
    int sibling_count = 0;
    while (child && sibling_count < 24 && visited + static_cast<int>(bfs.size()) < 160) {
      bfs.push({child, cur.depth + 1});
      ComPtr<IUIAutomationElement> next;
      if (FAILED(walker->GetNextSiblingElement(child.Get(), &next))) {
        break;
      }
      child = std::move(next);
      ++sibling_count;
    }
  }
  return std::string();
}

std::string ReadClipboardUnicodeText(HWND own_window,
                                     uint32_t last_seq,
                                     uint32_t* out_seq,
                                     size_t max_wchars) {
  const DWORD seq = GetClipboardSequenceNumber();
  if (out_seq) {
    *out_seq = static_cast<uint32_t>(seq);
  }
  if (seq == 0 || static_cast<uint32_t>(seq) == last_seq) {
    return std::string();
  }
  if (!IsClipboardFormatAvailable(CF_UNICODETEXT)) {
    return std::string();
  }
  if (!OpenClipboard(own_window)) {
    return std::string();
  }
  std::string text;
  HANDLE data = GetClipboardData(CF_UNICODETEXT);
  if (data) {
    const auto* raw = static_cast<const wchar_t*>(GlobalLock(data));
    if (raw) {
      const size_t cap = max_wchars + 256;
      const size_t len = wcsnlen(raw, cap);
      text = CleanAndClipUtf8(std::wstring(raw, len), max_wchars);
      GlobalUnlock(data);
    }
  }
  CloseClipboard();
  return text;
}

std::vector<uint8_t> CropBgra(const std::vector<uint8_t>& src,
                              int src_w,
                              int src_h,
                              int x0,
                              int y0,
                              int w,
                              int h) {
  if (w <= 0 || h <= 0 || src_w <= 0 || src_h <= 0) {
    return {};
  }
  x0 = std::clamp(x0, 0, src_w - 1);
  y0 = std::clamp(y0, 0, src_h - 1);
  w = std::min(w, src_w - x0);
  h = std::min(h, src_h - y0);
  if (w <= 0 || h <= 0) {
    return {};
  }
  std::vector<uint8_t> out(static_cast<size_t>(w) * h * 4);
  const size_t dst_stride = static_cast<size_t>(w) * 4;
  const size_t src_stride = static_cast<size_t>(src_w) * 4;
  for (int y = 0; y < h; ++y) {
    const uint8_t* row =
        src.data() + static_cast<size_t>(y0 + y) * src_stride +
        static_cast<size_t>(x0) * 4;
    std::memcpy(out.data() + static_cast<size_t>(y) * dst_stride, row,
                dst_stride);
  }
  return out;
}

// 2x bilinear upscale improves Windows.Media.Ocr recognition on small HUD digits.
std::vector<uint8_t> Upscale2xBgra(const uint8_t* src,
                                   int w,
                                   int h,
                                   int* out_w,
                                   int* out_h) {
  const int dw = w * 2;
  const int dh = h * 2;
  if (out_w) *out_w = dw;
  if (out_h) *out_h = dh;
  std::vector<uint8_t> dst(static_cast<size_t>(dw) * dh * 4);
  for (int y = 0; y < dh; ++y) {
    const int sy0 = std::min(y / 2, h - 1);
    const int sy1 = std::min(sy0 + 1, h - 1);
    const int wy = (y & 1) ? 1 : 0;
    for (int x = 0; x < dw; ++x) {
      const int sx0 = std::min(x / 2, w - 1);
      const int sx1 = std::min(sx0 + 1, w - 1);
      const int wx = (x & 1) ? 1 : 0;

      const size_t i00 = (static_cast<size_t>(sy0) * w + sx0) * 4;
      const size_t i10 = (static_cast<size_t>(sy0) * w + sx1) * 4;
      const size_t i01 = (static_cast<size_t>(sy1) * w + sx0) * 4;
      const size_t i11 = (static_cast<size_t>(sy1) * w + sx1) * 4;
      const size_t di = (static_cast<size_t>(y) * dw + x) * 4;

      for (int c = 0; c < 3; ++c) {
        const int top = wx ? (src[i00 + c] + src[i10 + c]) >> 1 : src[i00 + c];
        const int bot = wx ? (src[i01 + c] + src[i11 + c]) >> 1 : src[i01 + c];
        dst[di + c] = static_cast<uint8_t>(wy ? (top + bot) >> 1 : top);
      }
      dst[di + 3] = 255;
    }
  }
  return dst;
}

uint64_t QuantizedRoiHash(const std::vector<uint8_t>& src,
                          int src_w,
                          int src_h,
                          int x0,
                          int y0,
                          int w,
                          int h) {
  if (src.empty() || src_w <= 0 || src_h <= 0 || w <= 0 || h <= 0) {
    return 0;
  }
  x0 = std::clamp(x0, 0, src_w - 1);
  y0 = std::clamp(y0, 0, src_h - 1);
  w = std::min(w, src_w - x0);
  h = std::min(h, src_h - y0);
  uint64_t hash = 14695981039346656037ULL;
  const int step_x = std::max(1, w / 24);
  const int step_y = std::max(1, h / 16);
  for (int y = y0; y < y0 + h; y += step_y) {
    for (int x = x0; x < x0 + w; x += step_x) {
      const size_t idx = (static_cast<size_t>(y) * src_w + x) * 4;
      const uint8_t lum = static_cast<uint8_t>(
          (src[idx] * 29 + src[idx + 1] * 150 + src[idx + 2] * 77) >> 8);
      // Quantize to 16 levels to resist minor subpixel/compression jitter.
      hash ^= static_cast<uint64_t>(lum >> 4);
      hash *= 1099511628211ULL;
    }
  }
  return hash;
}

enum class ShieldPixel {
  kNone,
  kWhite,
  kBlue,
  kPurple,
  kRed,
  kGold,
  kTrack,
};

ShieldPixel ClassifyShieldPixel(uint8_t b, uint8_t g, uint8_t r) {
  const int ir = static_cast<int>(r);
  const int ig = static_cast<int>(g);
  const int ib = static_cast<int>(b);
  const int mx = std::max({ir, ig, ib});
  const int mn = std::min({ir, ig, ib});
  const int lum = (ib * 29 + ig * 150 + ir * 77) >> 8;

  // Mythic Red Evo Shield
  if (ir >= 185 && (ir - ig) >= 85 && (ir - ib) >= 85) {
    return ShieldPixel::kRed;
  }
  // Gold Shield
  if (ir >= 190 && ig >= 135 && ib <= 110 && (ir - ib) >= 85 &&
      (ig - ib) >= 40) {
    return ShieldPixel::kGold;
  }
  // Purple Evo Shield
  if (ib >= 155 && ir >= 115 && ((ir + ib) - 2 * ig) >= 80) {
    return ShieldPixel::kPurple;
  }
  // Blue Evo Shield
  if (ib >= 170 && ig >= 95 && (ib - ir) >= 50) {
    return ShieldPixel::kBlue;
  }
  // White Evo Shield
  if (ir >= 188 && ig >= 188 && ib >= 188 && (mx - mn) <= 32) {
    return ShieldPixel::kWhite;
  }
  // Dark semi-transparent empty shield cell track
  if (lum >= 12 && lum <= 105 && (mx - mn) <= 35) {
    return ShieldPixel::kTrack;
  }
  return ShieldPixel::kNone;
}

bool IsHpWhitePixel(uint8_t b, uint8_t g, uint8_t r) {
  const int mx = std::max({static_cast<int>(r), static_cast<int>(g),
                           static_cast<int>(b)});
  const int mn = std::min({static_cast<int>(r), static_cast<int>(g),
                           static_cast<int>(b)});
  return r >= 200 && g >= 200 && b >= 200 && (mx - mn) <= 32;
}

bool IsHpRedPixel(uint8_t b, uint8_t g, uint8_t r) {
  return r >= 185 && g <= 95 && b <= 95 && (static_cast<int>(r) - g) >= 95;
}

bool IsDarkTrackPixel(uint8_t b, uint8_t g, uint8_t r) {
  const int lum = (b * 29 + g * 150 + r * 77) >> 8;
  const int mx = std::max({static_cast<int>(r), static_cast<int>(g),
                           static_cast<int>(b)});
  const int mn = std::min({static_cast<int>(r), static_cast<int>(g),
                           static_cast<int>(b)});
  return lum >= 10 && lum <= 115 && (mx - mn) <= 40;
}

// Detects active game viewport (handles both native 1920x1200 16:10 and
// 1920x1080 letterboxed with top/bottom black bars on a 1920x1200 screen).
void DetectActiveViewport(const std::vector<uint8_t>& bgra,
                          int width,
                          int height,
                          int* out_top,
                          int* out_bottom) {
  auto row_mean_lum = [&](int y) -> double {
    if (y < 0 || y >= height) return 255.0;
    const int x0 = width / 6;
    const int x1 = (width * 5) / 6;
    const int step = std::max(1, (x1 - x0) / 64);
    double sum = 0.0;
    int count = 0;
    for (int x = x0; x < x1; x += step) {
      const size_t idx = (static_cast<size_t>(y) * width + x) * 4;
      sum += (bgra[idx] * 29 + bgra[idx + 1] * 150 + bgra[idx + 2] * 77) >> 8;
      ++count;
    }
    return count > 0 ? sum / count : 255.0;
  };

  int top = 0;
  int bottom = height;
  const int max_bar = height / 8;  // Up to 12.5% per side.
  if (row_mean_lum(2) < 8.0 && row_mean_lum(height - 3) < 8.0) {
    while (top < max_bar && row_mean_lum(top) < 8.0) {
      ++top;
    }
    while (bottom > height - max_bar && row_mean_lum(bottom - 1) < 8.0) {
      --bottom;
    }
    // Only accept symmetric letterbox bars (>= 20px each side).
    if (top < 20 || (height - bottom) < 20 || (bottom - top) < height / 2) {
      top = 0;
      bottom = height;
    }
  }
  *out_top = top;
  *out_bottom = bottom;
}

ComPtr<OcrAbi::IOcrEngine> CreateOcrEngineForTag(const wchar_t* lang_tag) {
  ComPtr<OcrAbi::IOcrEngineStatics> statics;
  HSTRING_HEADER class_hdr{};
  HSTRING class_name = nullptr;
  if (FAILED(WindowsCreateStringReference(
          RuntimeClass_Windows_Media_Ocr_OcrEngine,
          static_cast<UINT32>(wcslen(RuntimeClass_Windows_Media_Ocr_OcrEngine)),
          &class_hdr, &class_name))) {
    return nullptr;
  }
  if (FAILED(RoGetActivationFactory(class_name, IID_PPV_ARGS(&statics))) ||
      !statics) {
    return nullptr;
  }

  if (lang_tag && lang_tag[0] != L'\0') {
    ComPtr<GlobAbi::ILanguageFactory> lang_factory;
    HSTRING_HEADER lang_cls_hdr{};
    HSTRING lang_cls = nullptr;
    if (SUCCEEDED(WindowsCreateStringReference(
            RuntimeClass_Windows_Globalization_Language,
            static_cast<UINT32>(
                wcslen(RuntimeClass_Windows_Globalization_Language)),
            &lang_cls_hdr, &lang_cls)) &&
        SUCCEEDED(RoGetActivationFactory(lang_cls,
                                         IID_PPV_ARGS(&lang_factory))) &&
        lang_factory) {
      HSTRING_HEADER tag_hdr{};
      HSTRING tag_str = nullptr;
      if (SUCCEEDED(WindowsCreateStringReference(
              lang_tag, static_cast<UINT32>(wcslen(lang_tag)), &tag_hdr,
              &tag_str))) {
        ComPtr<GlobAbi::ILanguage> lang;
        if (SUCCEEDED(lang_factory->CreateLanguage(tag_str, &lang)) && lang) {
          ComPtr<OcrAbi::IOcrEngine> engine;
          if (SUCCEEDED(
                  statics->TryCreateFromLanguage(lang.Get(), &engine)) &&
              engine) {
            return engine;
          }
        }
      }
    }
  }

  ComPtr<OcrAbi::IOcrEngine> fallback;
  if (SUCCEEDED(statics->TryCreateFromUserProfileLanguages(&fallback))) {
    return fallback;
  }
  return nullptr;
}

}  // namespace

struct NativePerception::OcrEngines {
  ComPtr<OcrAbi::IOcrEngine> en_engine;
  ComPtr<OcrAbi::IOcrEngine> zh_engine;
  ComPtr<StreamsAbi::IBufferFactory> buffer_factory;
  ComPtr<ImagingAbi::ISoftwareBitmapStatics> bitmap_statics;
  bool initialized = false;

  void EnsureInit() {
    if (initialized) {
      return;
    }
    initialized = true;

    HSTRING_HEADER buf_hdr{};
    HSTRING buf_cls = nullptr;
    if (SUCCEEDED(WindowsCreateStringReference(
            RuntimeClass_Windows_Storage_Streams_Buffer,
            static_cast<UINT32>(
                wcslen(RuntimeClass_Windows_Storage_Streams_Buffer)),
            &buf_hdr, &buf_cls))) {
      RoGetActivationFactory(buf_cls, IID_PPV_ARGS(&buffer_factory));
    }

    HSTRING_HEADER bmp_hdr{};
    HSTRING bmp_cls = nullptr;
    if (SUCCEEDED(WindowsCreateStringReference(
            RuntimeClass_Windows_Graphics_Imaging_SoftwareBitmap,
            static_cast<UINT32>(
                wcslen(RuntimeClass_Windows_Graphics_Imaging_SoftwareBitmap)),
            &bmp_hdr, &bmp_cls))) {
      RoGetActivationFactory(bmp_cls, IID_PPV_ARGS(&bitmap_statics));
    }

    en_engine = CreateOcrEngineForTag(L"en-US");
    zh_engine = CreateOcrEngineForTag(L"zh-Hans-CN");
    if (!en_engine) {
      en_engine = zh_engine;
    }
    if (!zh_engine) {
      zh_engine = en_engine;
    }
  }
};

NativePerception::NativePerception()
    : ocr_(std::make_unique<OcrEngines>()),
      worker_(&NativePerception::WorkerLoop, this) {}

NativePerception::~NativePerception() {
  {
    std::lock_guard<std::mutex> lock(queue_mutex_);
    stopping_ = true;
  }
  queue_cv_.notify_all();
  if (worker_.joinable()) {
    worker_.join();
  }
  if (focused_raw_) {
    static_cast<IUIAutomationElement*>(focused_raw_)->Release();
    focused_raw_ = nullptr;
  }
  if (uia_raw_) {
    static_cast<IUIAutomation*>(uia_raw_)->Release();
    uia_raw_ = nullptr;
  }
}

void NativePerception::EnsureUiaOnUiThread() {
  if (uia_raw_) {
    return;
  }
  IUIAutomation* uia = nullptr;
  if (SUCCEEDED(CoCreateInstance(CLSID_CUIAutomation, nullptr,
                                 CLSCTX_INPROC_SERVER, IID_IUIAutomation,
                                 reinterpret_cast<void**>(&uia))) &&
      uia) {
    uia_raw_ = uia;
  }
}

void NativePerception::WorkerLoop() {
  const HRESULT ro_hr = RoInitialize(RO_INIT_MULTITHREADED);
  for (;;) {
    std::function<void()> task;
    {
      std::unique_lock<std::mutex> lock(queue_mutex_);
      queue_cv_.wait(lock, [this] { return stopping_ || !tasks_.empty(); });
      if (stopping_ && tasks_.empty()) {
        break;
      }
      task = std::move(tasks_.front());
      tasks_.pop();
    }
    if (task) {
      task();
    }
  }
  // Release WinRT COM objects BEFORE RoUninitialize.
  ocr_.reset();
  if (SUCCEEDED(ro_hr)) {
    RoUninitialize();
  }
}

void NativePerception::PostWorkerTask(std::function<void()> task) {
  {
    std::lock_guard<std::mutex> lock(queue_mutex_);
    if (stopping_) {
      return;
    }
    tasks_.push(std::move(task));
  }
  queue_cv_.notify_one();
}

WorkTextSnapshot NativePerception::ReadWorkTextOnUiThread(
    HWND own_window,
    HWND target,
    const std::string& process_lower,
    uint32_t last_clipboard_seq,
    int max_chars) {
  WorkTextSnapshot result;
  const size_t cap = static_cast<size_t>(std::clamp(max_chars, 200, 3000));

  // Clipboard text (fast sequence-number guarded read).
  result.clipboard_text = ReadClipboardUnicodeText(
      own_window, last_clipboard_seq, &result.clipboard_seq, cap);

  if (!target || target == own_window) {
    return result;
  }

  EnsureUiaOnUiThread();
  auto* uia = static_cast<IUIAutomation*>(uia_raw_);
  if (!uia) {
    return result;
  }

  if (IsBrowserProcess(process_lower)) {
    result.url = ExtractBrowserUrlBounded(uia, target);
  }

  ComPtr<IUIAutomationElement> focused;
  if (GetForegroundWindow() == target) {
    if (FAILED(uia->GetFocusedElement(&focused)) || !focused) {
      return result;
    }
    if (focused_raw_) {
      static_cast<IUIAutomationElement*>(focused_raw_)->Release();
    }
    focused_raw_ = focused.Get();
    static_cast<IUIAutomationElement*>(focused_raw_)->AddRef();
    focused_window_ = target;
  } else if (focused_raw_ && focused_window_ == target) {
    focused = static_cast<IUIAutomationElement*>(focused_raw_);
  } else {
    return result;
  }

  // 1. Try TextPattern: selected text + visible range (or bounded doc prefix).
  ComPtr<IUIAutomationTextPattern> text_pat;
  if (SUCCEEDED(focused->GetCurrentPatternAs(
          UIA_TextPatternId, IID_PPV_ARGS(&text_pat))) &&
      text_pat) {
    ComPtr<IUIAutomationTextRangeArray> selection;
    if (SUCCEEDED(text_pat->GetSelection(&selection)) && selection) {
      int sel_count = 0;
      if (SUCCEEDED(selection->get_Length(&sel_count)) && sel_count > 0) {
        ComPtr<IUIAutomationTextRange> range;
        if (SUCCEEDED(selection->GetElement(0, &range)) && range) {
          BSTR sel_bstr = nullptr;
          if (SUCCEEDED(range->GetText(static_cast<int>(cap), &sel_bstr)) &&
              sel_bstr) {
            result.selected_text =
                CleanAndClipUtf8(BstrToWstring(sel_bstr), cap);
            SysFreeString(sel_bstr);
          }
        }
      }
    }

    ComPtr<IUIAutomationTextRangeArray> visible;
    if (SUCCEEDED(text_pat->GetVisibleRanges(&visible)) && visible) {
      int vis_count = 0;
      if (SUCCEEDED(visible->get_Length(&vis_count)) && vis_count > 0) {
        std::wstring joined;
        const int take = std::min(vis_count, 16);
        for (int i = 0; i < take && joined.size() < cap; ++i) {
          ComPtr<IUIAutomationTextRange> vr;
          if (SUCCEEDED(visible->GetElement(i, &vr)) && vr) {
            BSTR b = nullptr;
            const int rem = static_cast<int>(cap - joined.size());
            if (SUCCEEDED(vr->GetText(rem, &b)) && b) {
              if (!joined.empty()) joined.push_back(L'\n');
              joined += BstrToWstring(b);
              SysFreeString(b);
            }
          }
        }
        result.focused_text = CleanAndClipUtf8(joined, cap);
      }
    }

    if (result.focused_text.empty()) {
      ComPtr<IUIAutomationTextRange> doc;
      if (SUCCEEDED(text_pat->get_DocumentRange(&doc)) && doc) {
        BSTR doc_bstr = nullptr;
        if (SUCCEEDED(doc->GetText(static_cast<int>(cap), &doc_bstr)) &&
            doc_bstr) {
          result.focused_text = CleanAndClipUtf8(BstrToWstring(doc_bstr), cap);
          SysFreeString(doc_bstr);
        }
      }
    }
  }

  // 2. Try ValuePattern (editors, terminals, inputs).
  if (result.focused_text.empty()) {
    ComPtr<IUIAutomationValuePattern> val_pat;
    if (SUCCEEDED(focused->GetCurrentPatternAs(
            UIA_ValuePatternId, IID_PPV_ARGS(&val_pat))) &&
        val_pat) {
      BSTR val_bstr = nullptr;
      if (SUCCEEDED(val_pat->get_CurrentValue(&val_bstr)) && val_bstr) {
        result.focused_text = CleanAndClipUtf8(BstrToWstring(val_bstr), cap);
        SysFreeString(val_bstr);
      }
    }
  }

  // 3. Fallback: focused control accessible name.
  if (result.focused_text.empty()) {
    BSTR name_bstr = nullptr;
    if (SUCCEEDED(focused->get_CurrentName(&name_bstr)) && name_bstr) {
      result.focused_text = CleanAndClipUtf8(BstrToWstring(name_bstr), 300);
      SysFreeString(name_bstr);
    }
  }

  return result;
}

std::string NativePerception::RunOcrBgraOnWorker(const uint8_t* bgra,
                                                 int width,
                                                 int height,
                                                 bool prefer_english,
                                                 bool upscale_small) {
  if (!bgra || width <= 8 || height <= 8 || !ocr_) {
    return std::string();
  }
  ocr_->EnsureInit();
  auto& engine = prefer_english ? ocr_->en_engine : ocr_->zh_engine;
  if (!engine || !ocr_->buffer_factory || !ocr_->bitmap_statics) {
    return std::string();
  }

  std::vector<uint8_t> upscaled;
  const uint8_t* src = bgra;
  int w = width;
  int h = height;
  if (upscale_small && (w < 760 || h < 280) && w * 2 <= 2400 && h * 2 <= 1600) {
    upscaled = Upscale2xBgra(bgra, width, height, &w, &h);
    src = upscaled.data();
  }

  const UINT32 byte_size = static_cast<UINT32>(static_cast<size_t>(w) * h * 4);
  ComPtr<StreamsAbi::IBuffer> buffer;
  if (FAILED(ocr_->buffer_factory->Create(byte_size, &buffer)) || !buffer) {
    return std::string();
  }
  if (FAILED(buffer->put_Length(byte_size))) {
    return std::string();
  }
  ComPtr<Windows::Storage::Streams::IBufferByteAccess> byte_access;
  if (FAILED(buffer.As(&byte_access)) || !byte_access) {
    return std::string();
  }
  byte* dst_bytes = nullptr;
  if (FAILED(byte_access->Buffer(&dst_bytes)) || !dst_bytes) {
    return std::string();
  }
  std::memcpy(dst_bytes, src, byte_size);

  ComPtr<ImagingAbi::ISoftwareBitmap> bitmap;
  if (FAILED(ocr_->bitmap_statics->CreateCopyWithAlphaFromBuffer(
          buffer.Get(), ImagingAbi::BitmapPixelFormat_Bgra8, w, h,
          ImagingAbi::BitmapAlphaMode_Ignore, &bitmap)) ||
      !bitmap) {
    return std::string();
  }

  ComPtr<FoundAbi::IAsyncOperation<OcrAbi::OcrResult*>> op;
  if (FAILED(engine->RecognizeAsync(bitmap.Get(), &op)) || !op) {
    return std::string();
  }

  HANDLE done_event = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (!done_event) {
    return std::string();
  }
  auto handler = Callback<
      FoundAbi::IAsyncOperationCompletedHandler<OcrAbi::OcrResult*>>(
      [done_event](FoundAbi::IAsyncOperation<OcrAbi::OcrResult*>*,
                   FoundAbi::AsyncStatus) -> HRESULT {
        SetEvent(done_event);
        return S_OK;
      });
  if (!handler || FAILED(op->put_Completed(handler.Get()))) {
    CloseHandle(done_event);
    return std::string();
  }
  const DWORD wait_rc = WaitForSingleObject(done_event, 1500);
  CloseHandle(done_event);
  if (wait_rc != WAIT_OBJECT_0) {
    return std::string();
  }

  ComPtr<OcrAbi::IOcrResult> ocr_res;
  if (FAILED(op->GetResults(&ocr_res)) || !ocr_res) {
    return std::string();
  }

  // Prefer line-by-line extraction to preserve HUD/code line breaks.
  ComPtr<CollAbi::IVectorView<OcrAbi::OcrLine*>> lines;
  if (SUCCEEDED(ocr_res->get_Lines(&lines)) && lines) {
    UINT32 count = 0;
    if (SUCCEEDED(lines->get_Size(&count)) && count > 0) {
      std::wstring combined;
      const UINT32 limit = std::min<UINT32>(count, 60);
      for (UINT32 i = 0; i < limit; ++i) {
        ComPtr<OcrAbi::IOcrLine> line;
        if (SUCCEEDED(lines->GetAt(i, &line)) && line) {
          HSTRING htext = nullptr;
          if (SUCCEEDED(line->get_Text(&htext)) && htext) {
            UINT32 len = 0;
            const wchar_t* raw = WindowsGetStringRawBuffer(htext, &len);
            if (raw && len > 0) {
              if (!combined.empty()) combined.push_back(L'\n');
              combined.append(raw, len);
            }
            WindowsDeleteString(htext);
          }
        }
      }
      return CleanAndClipUtf8(combined, 1800);
    }
  }

  HSTRING fallback_text = nullptr;
  if (SUCCEEDED(ocr_res->get_Text(&fallback_text)) && fallback_text) {
    UINT32 len = 0;
    const wchar_t* raw = WindowsGetStringRawBuffer(fallback_text, &len);
    std::string out =
        raw && len > 0 ? CleanAndClipUtf8(std::wstring(raw, len), 1800) : "";
    WindowsDeleteString(fallback_text);
    return out;
  }
  return std::string();
}

ApexHudAnalysis NativePerception::AnalyzeApexHudOnWorker(
    const std::vector<uint8_t>& bgra,
    int width,
    int height,
    bool run_top_right_ocr,
    bool run_center_ocr,
    uint64_t prev_top_right_hash,
    uint64_t prev_center_hash) {
  ApexHudAnalysis out;
  if (bgra.size() < static_cast<size_t>(width) * height * 4 || width < 640 ||
      height < 400) {
    return out;
  }

  int vp_top = 0;
  int vp_bottom = height;
  DetectActiveViewport(bgra, width, height, &vp_top, &vp_bottom);
  const int vp_h = vp_bottom - vp_top;
  out.viewport_width = width;
  out.viewport_height = vp_h;

  // --- 1. Bottom-Left Self Health & Evo Shield Bar Scan (< 2ms) ---
  // Anchored to bottom-left corner of active viewport (works on 1920x1200 16:10
  // as well as 16:9 1080p/2K/4K).
  const int hp_x0 = static_cast<int>(width * 0.055);
  const int hp_x1 = static_cast<int>(width * 0.225);
  const int hp_y0 = vp_top + static_cast<int>(vp_h * 0.905);
  const int hp_y1 = vp_top + static_cast<int>(vp_h * 0.968);
  const int min_bar_w = std::max(60, static_cast<int>(width * 0.065));

  int best_hp_y = -1;
  int best_hp_score = 0;
  int best_bar_x0 = hp_x0;
  int best_bar_x1 = hp_x1;
  int best_hp_pct = -1;
  bool best_hp_red = false;

  for (int y = hp_y0; y < hp_y1; ++y) {
    int white_cnt = 0;
    int red_cnt = 0;
    int track_cnt = 0;
    int first_bar = -1;
    int last_bar = -1;
    int last_filled = -1;

    for (int x = hp_x0; x < hp_x1; ++x) {
      const size_t idx = (static_cast<size_t>(y) * width + x) * 4;
      const uint8_t b = bgra[idx];
      const uint8_t g = bgra[idx + 1];
      const uint8_t r = bgra[idx + 2];
      const bool w_px = IsHpWhitePixel(b, g, r);
      const bool r_px = !w_px && IsHpRedPixel(b, g, r);
      const bool t_px = !w_px && !r_px && IsDarkTrackPixel(b, g, r);

      if (w_px || r_px || t_px) {
        if (first_bar < 0) first_bar = x;
        last_bar = x;
        if (w_px) {
          ++white_cnt;
          last_filled = x;
        } else if (r_px) {
          ++red_cnt;
          last_filled = x;
        } else {
          ++track_cnt;
        }
      }
    }

    const int filled = white_cnt + red_cnt;
    const int span = (first_bar >= 0 && last_bar > first_bar)
                         ? (last_bar - first_bar + 1)
                         : 0;
    if (span >= min_bar_w && filled >= 8) {
      const int total_bar_px = filled + track_cnt;
      // High horizontal density confirms this is a real UI bar, not scenery.
      if (total_bar_px * 100 >= span * 72) {
        const int score = total_bar_px + filled;
        if (score > best_hp_score) {
          best_hp_score = score;
          best_hp_y = y;
          best_bar_x0 = first_bar;
          best_bar_x1 = last_bar;
          const int filled_span =
              std::max(0, last_filled - first_bar + 1);
          best_hp_pct = std::clamp((filled_span * 100) / span, 0, 100);
          best_hp_red = red_cnt > white_cnt;
        }
      }
    }
  }

  if (best_hp_y >= 0) {
    // Verify multi-row consistency (at least 3px tall bar avoids 1px noise).
    int consistent_rows = 0;
    for (int dy = -2; dy <= 2; ++dy) {
      const int ry = best_hp_y + dy;
      if (ry < hp_y0 || ry >= hp_y1) continue;
      int row_hits = 0;
      for (int x = best_bar_x0; x <= best_bar_x1; ++x) {
        const size_t idx = (static_cast<size_t>(ry) * width + x) * 4;
        if (IsHpWhitePixel(bgra[idx], bgra[idx + 1], bgra[idx + 2]) ||
            IsHpRedPixel(bgra[idx], bgra[idx + 1], bgra[idx + 2]) ||
            IsDarkTrackPixel(bgra[idx], bgra[idx + 1], bgra[idx + 2])) {
          ++row_hits;
        }
      }
      if (row_hits * 100 >= (best_bar_x1 - best_bar_x0 + 1) * 65) {
        ++consistent_rows;
      }
    }

    if (consistent_rows >= 3) {
      out.hud_detected = true;
      out.hp_percent = best_hp_pct;
      out.knocked = best_hp_red && best_hp_pct <= 25;

      // Scan Evo Shield strip directly above the HP bar (8..32 px above).
      const int sh_y0 = std::max(vp_top, best_hp_y - std::max(28, vp_h / 36));
      const int sh_y1 = std::max(vp_top, best_hp_y - std::max(6, vp_h / 180));
      const int span = std::max(1, best_bar_x1 - best_bar_x0 + 1);

      int best_sh_filled = -1;
      int best_sh_pct = 0;
      std::array<int, 5> best_tier_counts = {0, 0, 0, 0, 0};

      for (int y = sh_y0; y < sh_y1; ++y) {
        std::array<int, 5> counts = {0, 0, 0, 0, 0};
        int track = 0;
        int last_filled = best_bar_x0 - 1;
        for (int x = best_bar_x0; x <= best_bar_x1; ++x) {
          const size_t idx = (static_cast<size_t>(y) * width + x) * 4;
          const ShieldPixel sp =
              ClassifyShieldPixel(bgra[idx], bgra[idx + 1], bgra[idx + 2]);
          switch (sp) {
            case ShieldPixel::kWhite:
              ++counts[0];
              last_filled = x;
              break;
            case ShieldPixel::kBlue:
              ++counts[1];
              last_filled = x;
              break;
            case ShieldPixel::kPurple:
              ++counts[2];
              last_filled = x;
              break;
            case ShieldPixel::kRed:
              ++counts[3];
              last_filled = x;
              break;
            case ShieldPixel::kGold:
              ++counts[4];
              last_filled = x;
              break;
            case ShieldPixel::kTrack:
              ++track;
              break;
            case ShieldPixel::kNone:
              break;
          }
        }
        const int colored =
            counts[0] + counts[1] + counts[2] + counts[3] + counts[4];
        if ((colored + track) * 100 >= span * 55 && colored > best_sh_filled) {
          best_sh_filled = colored;
          best_tier_counts = counts;
          const int filled_w = std::max(0, last_filled - best_bar_x0 + 1);
          best_sh_pct =
              colored < 6 ? 0 : std::clamp((filled_w * 100) / span, 0, 100);
        }
      }

      if (best_sh_filled >= 0) {
        out.shield_percent = best_sh_pct;
        // Prefer colored tiers over white if both appear (white cell border vs blue/purple/red/gold fill).
        int best_idx = -1;
        int best_cnt = 0;
        for (int i = 1; i < 5; ++i) {
          if (best_tier_counts[i] > best_cnt) {
            best_cnt = best_tier_counts[i];
            best_idx = i;
          }
        }
        if (best_cnt >= 6) {
          static const char* kTierNames[5] = {
              "white", "blue", "purple", "red", "gold"};
          out.shield_tier = kTierNames[best_idx];
        } else if (best_tier_counts[0] >= 10) {
          out.shield_tier = "white";
        } else {
          out.shield_tier = "none";
          out.shield_percent = 0;
        }
      } else {
        out.shield_tier = "none";
        out.shield_percent = 0;
      }
    }
  }

  // --- 2. Top-Right ROI (Squads Left / Kills / Damage / Kill Feed) ---
  const int tr_x0 = static_cast<int>(width * 0.70);
  const int tr_y0 = vp_top + static_cast<int>(vp_h * 0.015);
  const int tr_w = width - tr_x0 - 4;
  const int tr_h = static_cast<int>(vp_h * 0.27);
  out.top_right_hash =
      QuantizedRoiHash(bgra, width, height, tr_x0, tr_y0, tr_w, tr_h);

  if (run_top_right_ocr &&
      (prev_top_right_hash == 0 || out.top_right_hash != prev_top_right_hash)) {
    const auto crop = CropBgra(bgra, width, height, tr_x0, tr_y0, tr_w, tr_h);
    if (!crop.empty()) {
      out.top_right_ocr =
          RunOcrBgraOnWorker(crop.data(), tr_w, tr_h, true, true);
    }
  }

  // --- 3. Center-Upper Banner ROI (Round / Champion / Squad Eliminated / Knock) ---
  const int ct_x0 = static_cast<int>(width * 0.24);
  const int ct_y0 = vp_top + static_cast<int>(vp_h * 0.09);
  const int ct_w = static_cast<int>(width * 0.52);
  const int ct_h = static_cast<int>(vp_h * 0.26);
  out.center_hash =
      QuantizedRoiHash(bgra, width, height, ct_x0, ct_y0, ct_w, ct_h);

  if (run_center_ocr &&
      (prev_center_hash == 0 || out.center_hash != prev_center_hash)) {
    const auto crop = CropBgra(bgra, width, height, ct_x0, ct_y0, ct_w, ct_h);
    if (!crop.empty()) {
      out.center_ocr = RunOcrBgraOnWorker(crop.data(), ct_w, ct_h, true, false);
    }
  }

  return out;
}
