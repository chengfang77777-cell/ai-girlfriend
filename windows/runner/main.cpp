#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>
#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"
#include "window_state.h"

namespace {

// "AI" and the two Chinese characters for "girlfriend", escaped so that this
// file stays ASCII.
constexpr const wchar_t kWindowTitle[] = L"AI \u5973\u53cb";

// Two copies would fight over the same chat database, so a second start only
// brings the running one to the front. Returns nullptr when this copy should
// exit. The handle is held until the process ends.
HANDLE ClaimSingleInstance(const std::vector<std::string>& arguments) {
  const HANDLE mutex =
      CreateMutexW(nullptr, TRUE, L"Local\\ai_girlfriend_single_instance");
  if (!mutex || GetLastError() != ERROR_ALREADY_EXISTS) {
    return mutex;
  }
  // Started by the app itself after restoring a backup: the old copy is about
  // to quit, so wait for it.
  const bool restarted =
      std::find(arguments.begin(), arguments.end(), "--restarted") !=
      arguments.end();
  const DWORD wait = WaitForSingleObject(mutex, restarted ? 20000 : 0);
  if (wait == WAIT_OBJECT_0 || wait == WAIT_ABANDONED) {
    return mutex;
  }
  if (const HWND running =
          FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", kWindowTitle)) {
    DWORD pid = 0;
    GetWindowThreadProcessId(running, &pid);
    AllowSetForegroundWindow(pid);
    PostMessageW(running, window_state::ShowMessage(), 0, 0);
  }
  CloseHandle(mutex);
  return nullptr;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  const HANDLE instance_lock = ClaimSingleInstance(GetCommandLineArguments());
  if (!instance_lock) {
    return EXIT_SUCCESS;
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(kWindowTitle, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
