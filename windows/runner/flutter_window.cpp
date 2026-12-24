#include "flutter_window.h"

#include <optional>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "window_state.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  // Open where it was last time, before the first frame is drawn.
  window_state::Placement placement;
  if (window_state::LoadMain(&placement)) {
    SetWindowPos(GetHandle(), nullptr, placement.rect.left, placement.rect.top,
                 placement.rect.right - placement.rect.left,
                 placement.rect.bottom - placement.rect.top,
                 SWP_NOZORDER | SWP_NOACTIVATE);
    start_maximized_ = placement.maximized;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  focus_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "ai_girlfriend/window_focus",
      &flutter::StandardMethodCodec::GetInstance());
  focus_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() != "restoreInputFocus") {
          result->NotImplemented();
          return;
        }
        // WebView2 mouse input can focus its child HWND. Return keyboard input
        // to Flutter, but never activate our app over another foreground app.
        const HWND foreground = GetForegroundWindow();
        const bool is_foreground = foreground &&
            GetAncestor(foreground, GA_ROOT) == GetHandle();
        if (is_foreground && flutter_controller_) {
          SetFocus(flutter_controller_->view()->GetNativeWindow());
        }
        result->Success(flutter::EncodableValue(is_foreground));
      });

  desktop_bridge_ = std::make_unique<DesktopBridge>(
      flutter_controller_->engine()->messenger(), GetHandle());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (start_maximized_) {
      ShowWindow(GetHandle(), SW_SHOWMAXIMIZED);
    } else {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  desktop_bridge_ = nullptr;
  focus_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Tray, push-to-talk timer and microphone messages belong to the bridge.
  if (desktop_bridge_) {
    std::optional<LRESULT> handled =
        desktop_bridge_->HandleMessage(hwnd, message, wparam, lparam);
    if (handled) {
      return *handled;
    }
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
