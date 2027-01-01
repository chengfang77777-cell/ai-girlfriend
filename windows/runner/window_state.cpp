#include "window_state.h"

#include <climits>
#include <string>

namespace window_state {

namespace {

std::wstring FilePath() {
  wchar_t base[MAX_PATH];
  const DWORD length = GetEnvironmentVariableW(L"LOCALAPPDATA", base, MAX_PATH);
  if (length == 0 || length >= MAX_PATH) {
    return std::wstring();
  }
  const std::wstring folder = std::wstring(base) + L"\\ai_girlfriend";
  CreateDirectoryW(folder.c_str(), nullptr);
  return folder + L"\\window.ini";
}

int Read(const std::wstring& path, const wchar_t* section,
         const wchar_t* key) {
  wchar_t text[32];
  GetPrivateProfileStringW(section, key, L"", text, 32, path.c_str());
  wchar_t* end = nullptr;
  const long value = wcstol(text, &end, 10);
  return end == text ? INT_MIN : static_cast<int>(value);
}

void Write(const std::wstring& path, const wchar_t* section,
           const wchar_t* key, int value) {
  WritePrivateProfileStringW(section, key, std::to_wstring(value).c_str(),
                             path.c_str());
}

// At least a good part of the title bar area has to be on a screen that
// exists now, otherwise the window could not be reached.
bool Reachable(const RECT& rect) {
  RECT top = rect;
  top.bottom = top.top + 40;
  const HMONITOR monitor = MonitorFromRect(&top, MONITOR_DEFAULTTONULL);
  if (!monitor) {
    return false;
  }
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  RECT visible{};
  return GetMonitorInfo(monitor, &info) &&
         IntersectRect(&visible, &top, &info.rcWork) &&
         visible.right - visible.left >= 120;
}

}  // namespace

bool LoadMain(Placement* placement) {
  const std::wstring path = FilePath();
  if (path.empty()) {
    return false;
  }
  const int x = Read(path, L"main", L"x");
  const int y = Read(path, L"main", L"y");
  const int width = Read(path, L"main", L"width");
  const int height = Read(path, L"main", L"height");
  if (x == INT_MIN || y == INT_MIN || width < 300 || height < 300 ||
      width > 20000 || height > 20000) {
    return false;
  }
  placement->rect = RECT{x, y, x + width, y + height};
  placement->maximized = Read(path, L"main", L"maximized") == 1;
  return Reachable(placement->rect);
}

bool LoadPet(POINT* foot) {
  const std::wstring path = FilePath();
  if (path.empty()) {
    return false;
  }
  const int x = Read(path, L"pet", L"foot_x");
  const int y = Read(path, L"pet", L"foot_y");
  if (x == INT_MIN || y == INT_MIN) {
    return false;
  }
  *foot = POINT{x, y};
  // One pixel up: standing on the lower edge is still on that monitor.
  return MonitorFromPoint(POINT{x, y - 1}, MONITOR_DEFAULTTONULL) != nullptr;
}

void SaveMain(const Placement& placement) {
  const std::wstring path = FilePath();
  if (path.empty()) {
    return;
  }
  const RECT& rect = placement.rect;
  Write(path, L"main", L"x", rect.left);
  Write(path, L"main", L"y", rect.top);
  Write(path, L"main", L"width", rect.right - rect.left);
  Write(path, L"main", L"height", rect.bottom - rect.top);
  Write(path, L"main", L"maximized", placement.maximized ? 1 : 0);
}

void SavePet(POINT foot) {
  const std::wstring path = FilePath();
  if (path.empty()) {
    return;
  }
  Write(path, L"pet", L"foot_x", foot.x);
  Write(path, L"pet", L"foot_y", foot.y);
}

UINT ShowMessage() {
  static const UINT message =
      RegisterWindowMessageW(L"ai_girlfriend_show_existing_window");
  return message;
}

}  // namespace window_state
