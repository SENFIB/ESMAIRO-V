#include "wintun_adapter.h"
#include <jni.h>
#include <memory>
#include <string>
#include <vector>

namespace {
using esmairo::WintunAdapter;
WintunAdapter* Adapter(jlong value) {
  return reinterpret_cast<WintunAdapter*>(static_cast<intptr_t>(value));
}
void IoException(JNIEnv* env, const std::string& message) {
  jclass type = env->FindClass("java/io/IOException");
  if (type) env->ThrowNew(type, message.c_str());
}
std::wstring AsWide(JNIEnv* env, jstring value) {
  if (!value) return {};
  const jchar* chars = env->GetStringChars(value, nullptr);
  if (!chars) return {};
  const auto count = env->GetStringLength(value);
  static_assert(sizeof(wchar_t) == sizeof(jchar), "Windows UTF-16 required");
  std::wstring result(reinterpret_cast<const wchar_t*>(chars), count);
  env->ReleaseStringChars(value, chars);
  return result;
}
}  // namespace

extern "C" {
JNIEXPORT jlong JNICALL Java_net_daniellehmann_l2tpvpn_windows_WindowsTun_nativeOpen(
    JNIEnv* env, jclass, jstring path, jstring name) {
  auto adapter = std::make_unique<WintunAdapter>();
  std::string error;
  const auto dll = AsWide(env, path);
  const auto adapter_name = AsWide(env, name);
  if (env->ExceptionCheck()) return 0;
  if (!adapter->Start(dll, adapter_name, &error)) { IoException(env, error); return 0; }
  return static_cast<jlong>(reinterpret_cast<intptr_t>(adapter.release()));
}
JNIEXPORT jint JNICALL Java_net_daniellehmann_l2tpvpn_windows_WindowsTun_nativeRead(
    JNIEnv* env, jclass, jlong handle, jbyteArray output, jint offset, jint length) {
  if (!handle || !output || length <= 0 || length > 65535) { IoException(env, "Invalid receive buffer"); return -1; }
  std::vector<uint8_t> packet(static_cast<size_t>(length));
  std::string error;
  const int n = Adapter(handle)->Read(packet.data(), static_cast<uint32_t>(length), &error);
  if (n < 0) { if (!error.empty()) IoException(env, error); return -1; }
  env->SetByteArrayRegion(output, offset, n, reinterpret_cast<const jbyte*>(packet.data()));
  return n;
}
JNIEXPORT void JNICALL Java_net_daniellehmann_l2tpvpn_windows_WindowsTun_nativeWrite(
    JNIEnv* env, jclass, jlong handle, jbyteArray input, jint offset, jint length) {
  if (!handle || !input || length <= 0 || length > 65535) { IoException(env, "Invalid send buffer"); return; }
  std::vector<uint8_t> packet(static_cast<size_t>(length));
  env->GetByteArrayRegion(input, offset, length, reinterpret_cast<jbyte*>(packet.data()));
  if (env->ExceptionCheck()) return;
  std::string error;
  if (!Adapter(handle)->Write(packet.data(), static_cast<uint32_t>(length), &error)) IoException(env, error);
}
JNIEXPORT void JNICALL Java_net_daniellehmann_l2tpvpn_windows_WindowsTun_nativeStop(
    JNIEnv*, jclass, jlong handle) { if (handle) Adapter(handle)->Stop(); }
JNIEXPORT void JNICALL Java_net_daniellehmann_l2tpvpn_windows_WindowsTun_nativeDestroy(
    JNIEnv*, jclass, jlong handle) { delete Adapter(handle); }
}
