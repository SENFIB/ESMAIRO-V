#include "wintun_adapter.h"
#include <chrono>
#include <filesystem>
#include <future>
#include <iostream>
#include <thread>

int main(int argc, char** argv) {
  if (argc != 2) return 1;
  esmairo::WintunAdapter adapter;
  std::string error;
  if (adapter.Start(L"relative.dll", L"test", &error)) return 2;
  const auto dll = std::filesystem::absolute(argv[1]).wstring();
  if (!adapter.Start(dll, L"test", &error)) { std::cerr << error; return 3; }
  NET_LUID luid{};
  if (!adapter.GetLuid(&luid) || luid.Value != 123) return 4;
  auto reader = std::async(std::launch::async, [&] {
    uint8_t buffer[1500];
    std::string e;
    return adapter.Read(buffer, sizeof(buffer), &e);
  });
  // Ensure a blocked read does not prevent simultaneous sends.
  std::this_thread::sleep_for(std::chrono::milliseconds(50));
  auto writer = std::async(std::launch::async, [&] {
    uint8_t packet[] = {0x45, 0, 0, 20};
    std::string e;
    return adapter.Write(packet, sizeof(packet), &e);
  });
  const bool write_ready = writer.wait_for(std::chrono::seconds(2)) == std::future_status::ready;
  adapter.Stop();
  if (!write_ready || !writer.get()) return 5;
  if (reader.wait_for(std::chrono::seconds(2)) != std::future_status::ready || reader.get() != -1) return 6;
  if (adapter.GetLuid(&luid)) return 7;
  adapter.Stop();
  std::cout << "PASS: trusted path, concurrent packet I/O, stop wakeup and cleanup\n";
  return 0;
}
