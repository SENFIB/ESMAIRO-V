#include <windows.h>

#include "../window_routing.h"

int main() {
  const HINSTANCE instance = GetModuleHandle(nullptr);
  HWND parent = CreateWindowExW(
      0, L"STATIC", L"ESMAIRO test parent", WS_OVERLAPPEDWINDOW,
      0, 0, 120, 80, nullptr, nullptr, instance, nullptr);
  if (parent == nullptr) return 1;

  HWND child = CreateWindowExW(
      0, L"STATIC", L"ESMAIRO test child", WS_CHILD | WS_VISIBLE,
      0, 0, 100, 60, parent, nullptr, instance, nullptr);
  if (child == nullptr) {
    DestroyWindow(parent);
    return 2;
  }

  const bool resolved = esmairo::ResolveTopLevelWindow(child) == parent;
  const bool null_rejected = esmairo::ResolveTopLevelWindow(nullptr) == nullptr;
  DestroyWindow(child);
  DestroyWindow(parent);
  return resolved && null_rejected ? 0 : 3;
}
