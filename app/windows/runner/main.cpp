#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

// ESMAIRO-V: include the native VPN plugin registration.
#include <flutter/plugin_registrar_windows.h>

// Declared in vpn_plugin.cc (native/windows integration build).
void RegisterVpnPlugin(flutter::PluginRegistrarWindows* registrar);

int APIENTRY wWinMain(_In_ int argc, _In_ wchar_t* argv[], _In_ wchar_t* envp,
                      _In_ int cmd_show) {
  (void)envp;
  (void)cmd_show;

  // Attach to console when present (for headless logging) or create a window.
  ::AttachConsole(ATTACH_PARENT_PROCESS);
  ::freopen("CONOUT$", "w", stdout);
  ::freopen("CONOUT$", "w", stderr);

  flutter::DartProject project(L"data");
  project.set_dart_entrypoint_arguments(argv + 1, argc);

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(900, 720);
  if (!window.CreateAndShow(L"ESMAIRO-V", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  // ESMAIRO-V: register the native VPN engine (Wintun + WFP) with the Flutter engine.
  RegisterVpnPlugin(flutter::PluginRegistrarManager::GetInstance()
                        ->GetRegistrar<flutter::PluginRegistrarWindows>(window.GetFlutterViewId()));

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }
  ::FreeConsole();
  return EXIT_SUCCESS;
}
