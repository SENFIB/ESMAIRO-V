#include "wintun_adapter.h"
#include <filesystem>
#include <iostream>

// Creates and immediately removes a Wintun adapter/session; never installs
// addresses or routes. For disposable elevated CI VMs only.
int main(int argc, char** argv) {
  if (argc != 2) return 1;
  const auto dll = std::filesystem::absolute(argv[1]).wstring();
  esmairo::WintunAdapter adapter;
  std::string error;
  if (!adapter.Start(dll, L"ESMAIRO-CI-Smoke", &error)) {
    std::cerr << "Cannot start signed Wintun: " << error << ", Win32=" << GetLastError() << '\n';
    return 2;
  }
  NET_LUID luid{};
  if (!adapter.GetLuid(&luid) || luid.Value == 0) {
    std::cerr << "Wintun returned no interface LUID\n";
    adapter.Stop();
    return 3;
  }
  adapter.Stop();
  std::cout << "PASS: real signed Wintun adapter created, session opened and closed\n";
  return 0;
}
