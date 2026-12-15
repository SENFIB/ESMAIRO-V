#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project) : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      GetWidth(), GetHeight(), project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }
}

LRESULT FlutterWindow::MessageHandler(HWND hwnd, UINT const message, WPARAM const wparam,
                                      LPARAM const lparam) noexcept {
  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      return 0;
    case WM_DWMCOLORIZATIONCOLORCHANGED:
      flutter_controller_->engine()->UpdateSemanticsEnabled(
          flutter_controller_->engine()->semantics_enabled());
      break;
  }
  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
