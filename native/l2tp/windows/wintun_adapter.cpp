#include "wintun_adapter.h"

#ifdef _WIN32
#include <cstring>
#include <filesystem>
#include <utility>

namespace esmairo {
namespace {
void Error(std::string* out, const char* message) {
  if (out) *out = message;
}
template <typename T>
T Lookup(HMODULE module, const char* name) {
  return reinterpret_cast<T>(GetProcAddress(module, name));
}
}  // namespace

WintunAdapter::WintunAdapter() : stop_event_(CreateEventW(nullptr, TRUE, FALSE, nullptr)) {}
WintunAdapter::~WintunAdapter() {
  Stop();
  if (stop_event_) CloseHandle(stop_event_);
}

bool WintunAdapter::Start(const std::wstring& path, const std::wstring& name,
                          std::string* error) {
  std::lock_guard<std::shared_mutex> lock(mutex_);
  if (dll_ || !stop_event_ || name.empty() || !std::filesystem::path(path).is_absolute()) {
    Error(error, "Adapter already active, invalid path/name, or stop event unavailable");
    return false;
  }
  ResetEvent(stop_event_);
  dll_ = LoadLibraryExW(path.c_str(), nullptr,
      LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (!dll_) { Error(error, "Unable to load Wintun DLL"); return false; }
  const auto create = Lookup<CreateAdapter>(dll_, "WintunCreateAdapter");
  close_adapter_ = Lookup<CloseAdapter>(dll_, "WintunCloseAdapter");
  const auto start = Lookup<StartSession>(dll_, "WintunStartSession");
  end_session_ = Lookup<EndSession>(dll_, "WintunEndSession");
  const auto get_event = Lookup<GetReadEvent>(dll_, "WintunGetReadWaitEvent");
  receive_packet_ = Lookup<ReceivePacket>(dll_, "WintunReceivePacket");
  release_packet_ = Lookup<ReleasePacket>(dll_, "WintunReleaseReceivePacket");
  allocate_packet_ = Lookup<AllocatePacket>(dll_, "WintunAllocateSendPacket");
  send_packet_ = Lookup<SendPacket>(dll_, "WintunSendPacket");
  get_luid_ = Lookup<GetAdapterLuid>(dll_, "WintunGetAdapterLUID");
  if (!create || !close_adapter_ || !start || !end_session_ || !get_event ||
      !receive_packet_ || !release_packet_ || !allocate_packet_ || !send_packet_ || !get_luid_) {
    Error(error, "Wintun DLL is missing required exports"); CleanupLocked(); return false;
  }
  adapter_ = create(name.c_str(), L"ESMAIRO-V", nullptr);
  if (!adapter_) { Error(error, "Wintun adapter creation failed (administrator required)"); CleanupLocked(); return false; }
  session_ = start(adapter_, 0x400000);
  if (!session_) { Error(error, "Wintun session creation failed"); CleanupLocked(); return false; }
  read_event_ = get_event(session_);
  if (!read_event_) { Error(error, "Wintun read event unavailable"); CleanupLocked(); return false; }
  return true;
}

int WintunAdapter::Read(uint8_t* output, uint32_t capacity, std::string* error) {
  std::shared_lock<std::shared_mutex> lock(mutex_);
  if (!output || !capacity || !session_) { Error(error, "Wintun session unavailable"); return -1; }
  for (;;) {
    if (WaitForSingleObject(stop_event_, 0) == WAIT_OBJECT_0) return -1;
    DWORD size = 0;
    BYTE* packet = receive_packet_(session_, &size);
    if (packet) {
      if (size > capacity) { release_packet_(session_, packet); Error(error, "Packet exceeds buffer"); return -1; }
      std::memcpy(output, packet, size);
      release_packet_(session_, packet);
      return static_cast<int>(size);
    }
    if (GetLastError() != ERROR_NO_MORE_ITEMS) { Error(error, "Wintun receive failed"); return -1; }
    HANDLE events[] = {stop_event_, read_event_};
    if (WaitForMultipleObjects(2, events, FALSE, INFINITE) != WAIT_OBJECT_0 + 1) return -1;
  }
}

bool WintunAdapter::Write(const uint8_t* packet, uint32_t size, std::string* error) {
  std::shared_lock<std::shared_mutex> lock(mutex_);
  if (!session_ || !packet || !size || size > 65535 || WaitForSingleObject(stop_event_, 0) == WAIT_OBJECT_0) {
    Error(error, "Invalid packet or session unavailable"); return false;
  }
  BYTE* out = allocate_packet_(session_, size);
  if (!out) { Error(error, "Wintun send ring unavailable"); return false; }
  std::memcpy(out, packet, size);
  send_packet_(session_, out);
  return true;
}

bool WintunAdapter::GetLuid(NET_LUID* luid) {
  std::shared_lock<std::shared_mutex> lock(mutex_);
  if (!adapter_ || !luid || !get_luid_) return false;
  get_luid_(adapter_, luid);
  return true;
}

void WintunAdapter::Stop() {
  if (stop_event_) SetEvent(stop_event_);  // Unblock Read before taking its mutex.
  std::lock_guard<std::shared_mutex> lock(mutex_);
  CleanupLocked();
}

void WintunAdapter::CleanupLocked() {
  read_event_ = nullptr;
  if (session_ && end_session_) end_session_(std::exchange(session_, nullptr));
  if (adapter_ && close_adapter_) close_adapter_(std::exchange(adapter_, nullptr));
  if (dll_) FreeLibrary(std::exchange(dll_, nullptr));
  close_adapter_ = nullptr; end_session_ = nullptr; receive_packet_ = nullptr;
  release_packet_ = nullptr; allocate_packet_ = nullptr; send_packet_ = nullptr; get_luid_ = nullptr;
}
}  // namespace esmairo
#endif
