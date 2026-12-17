// A fake DLL for API/lifecycle tests only; never distributed or used as a VPN.
#include <winsock2.h>
#include <windows.h>
#include <iphlpapi.h>
#include <cstdint>

namespace {
HANDLE event_handle = nullptr;
BYTE send_buffer[65536];
}
extern "C" {
__declspec(dllexport) void* WINAPI WintunCreateAdapter(LPCWSTR, LPCWSTR, const GUID*) { return reinterpret_cast<void*>(1); }
__declspec(dllexport) void WINAPI WintunCloseAdapter(void*) {}
__declspec(dllexport) void* WINAPI WintunStartSession(void*, DWORD) {
  event_handle = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  return event_handle;
}
__declspec(dllexport) void WINAPI WintunEndSession(void*) { CloseHandle(event_handle); event_handle = nullptr; }
__declspec(dllexport) HANDLE WINAPI WintunGetReadWaitEvent(void*) { return event_handle; }
__declspec(dllexport) BYTE* WINAPI WintunReceivePacket(void*, DWORD*) { SetLastError(ERROR_NO_MORE_ITEMS); return nullptr; }
__declspec(dllexport) void WINAPI WintunReleaseReceivePacket(void*, BYTE*) {}
__declspec(dllexport) BYTE* WINAPI WintunAllocateSendPacket(void*, DWORD) { return send_buffer; }
__declspec(dllexport) void WINAPI WintunSendPacket(void*, BYTE*) {}
__declspec(dllexport) void WINAPI WintunGetAdapterLUID(void*, NET_LUID* luid) { luid->Value = 123; }
}
