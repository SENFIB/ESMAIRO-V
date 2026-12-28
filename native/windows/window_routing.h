#pragma once

#include <windows.h>

namespace esmairo {

// Flutter's native view is a child window. WindowProc delegates and the
// plugin's state/timer messages belong to the top-level ancestor instead.
inline HWND ResolveTopLevelWindow(HWND flutter_window) noexcept {
  return flutter_window == nullptr ? nullptr : GetAncestor(flutter_window, GA_ROOT);
}

}  // namespace esmairo
