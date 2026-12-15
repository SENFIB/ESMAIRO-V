#include "run_loop.h"

#include <flutter_windows.h>

RunLoop::RunLoop() {}
RunLoop::~RunLoop() {}

void RunLoop::Run() {
  bool keep_running = true;
  while (keep_running) {
    ProcessEvents();
    WaitForEvent(16);
    if (!quit_handlers_.empty()) keep_running = false;
  }
}

void RunLoop::RegisterQuitHandler(std::function<void()> quit_handler) {
  quit_handlers_.push(quit_handler);
}

void RunLoop::Quit() {
  if (!quit_handlers_.empty()) quit_handlers_.pop();
}

void RunLoop::WaitForEvent(DWORD milliseconds) { ::Sleep(milliseconds); }

void RunLoop::ProcessEvents() {
  MSG msg;
  while (::PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }
}
