#pragma once

#ifdef _WIN32
#include <winsock2.h>
#include <windows.h>
#include <iphlpapi.h>
#include <cstdint>
#include <mutex>
#include <shared_mutex>
#include <string>

namespace esmairo {

// Packet I/O only. Does not install routes, configure DNS, run L2TP, or guarantee
// leak protection. A caller must provide an absolute, trusted Wintun DLL path.
class WintunAdapter {
 public:
  WintunAdapter();
  ~WintunAdapter();
  WintunAdapter(const WintunAdapter&) = delete;
  WintunAdapter& operator=(const WintunAdapter&) = delete;

  bool Start(const std::wstring& dll_path, const std::wstring& name,
             std::string* error);
  // Returns bytes read, or -1 on stop/error. Blocks until a packet or Stop().
  int Read(uint8_t* output, uint32_t capacity, std::string* error);
  bool Write(const uint8_t* packet, uint32_t size, std::string* error);
  void Stop();
  bool GetLuid(NET_LUID* luid);

 private:
  using CreateAdapter = void* (WINAPI*)(LPCWSTR, LPCWSTR, const GUID*);
  using CloseAdapter = void (WINAPI*)(void*);
  using StartSession = void* (WINAPI*)(void*, DWORD);
  using EndSession = void (WINAPI*)(void*);
  using GetReadEvent = HANDLE (WINAPI*)(void*);
  using ReceivePacket = BYTE* (WINAPI*)(void*, DWORD*);
  using ReleasePacket = void (WINAPI*)(void*, BYTE*);
  using AllocatePacket = BYTE* (WINAPI*)(void*, DWORD);
  using SendPacket = void (WINAPI*)(void*, BYTE*);
  using GetAdapterLuid = void (WINAPI*)(void*, NET_LUID*);

  // One packet reader and one writer may run concurrently. Stop wakes the reader.
  std::shared_mutex mutex_;
  HANDLE stop_event_ = nullptr;
  HMODULE dll_ = nullptr;
  void* adapter_ = nullptr;
  void* session_ = nullptr;
  HANDLE read_event_ = nullptr;  // Borrowed from Wintun; never close directly.
  CloseAdapter close_adapter_ = nullptr;
  EndSession end_session_ = nullptr;
  ReceivePacket receive_packet_ = nullptr;
  ReleasePacket release_packet_ = nullptr;
  AllocatePacket allocate_packet_ = nullptr;
  SendPacket send_packet_ = nullptr;
  GetAdapterLuid get_luid_ = nullptr;
  void CleanupLocked();
};
}  // namespace esmairo
#endif
