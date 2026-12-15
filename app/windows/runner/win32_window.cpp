#include "win32_window.h"

#include <dwmapi.h>
#include <flutter_windows.h>
#include <shobjidl_core.h>

#include <sstream>
#include "resource.h"

Win32Window::Win32Window() {}

Win32Window::~Win32Window() { Destroy(); }

bool Win32Window::Create(const std::wstring& title, const Point& origin, const Size& size) {
  WNDCLASS window_class = RegisterWindowClass();
  const wchar_t* empty = L"";
  window_handle_ = CreateWindowEx(0, window_class.lpszClassName, title.c_str(),
      WS_OVERLAPPEDWINDOW, origin.x, origin.y, size.width, size.height, nullptr, nullptr,
      window_class.hInstance, this);
  if (!window_handle_) return false;
  current_width_ = size.width;
  current_height_ = size.height;
  return true;
}

void Win32Window::Destroy() {
  if (window_handle_) { DestroyWindow(window_handle_); window_handle_ = nullptr; }
}

HWND Win32Window::GetHandle() { return window_handle_; }

LRESULT CALLBACK Win32Window::WndProc(HWND const window, UINT const message,
                                      WPARAM const wparam, LPARAM const lparam) noexcept {
  if (message == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
    return DefWindowProc(window, message, wparam, lparam);
  }
  auto* self = reinterpret_cast<Win32Window*>(GetWindowLongPtr(window, GWLP_USERDATA));
  if (self) return self->MessageHandler(window, message, wparam, lparam);
  return DefWindowProc(window, message, wparam, lparam);
}

WNDCLASS Win32Window::RegisterWindowClass() {
  WNDCLASS window_class{};
  window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
  window_class.lpszClassName = kClassName;
  window_class.style = CS_HREDRAW | CS_VREDRAW;
  window_class.cbClsExtra = 0;
  window_class.cbWndExtra = 0;
  window_class.hInstance = GetModuleHandle(nullptr);
  window_class.hIcon = LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  window_class.hbrBackground = 0;
  window_class.lpszMenuName = nullptr;
  window_class.lpfnWndProc = WndProc;
  RegisterClass(&window_class);
  return window_class;
}

void Win32Window::SetChildContent(HWND content) { child_content_ = content; }

void Win32Window::SetQuitOnClose(bool quit_on_close) { quit_on_close_ = quit_on_close; }
bool Win32Window::GetQuitOnClose() { return quit_on_close_; }

void Win32Window::OnClose() {
  if (quit_on_close_) PostQuitMessage(0);
  else Destroy();
}

void Win32Window::SetWindowStyle(long style) {
  if (window_handle_) SetWindowLongPtr(window_handle_, GWL_STYLE, style);
}

void Win32Window::SizeConstraints() {}
void Win32Window::DestroyChildWindows() {}
