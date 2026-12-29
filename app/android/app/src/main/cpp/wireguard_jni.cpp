#include <jni.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

// This is the C ABI emitted by Go's c-shared build in WireGuard for Android.
// GoInt is word-sized; the official JNI wrapper uses long for the same field.
struct GoString {
    const char* str;
    long n;
};

struct WireGuardApi {
    void* library = nullptr;
    int32_t (*turnOn)(GoString, int32_t, GoString) = nullptr;
    void (*turnOff)(int32_t) = nullptr;
    int32_t (*getSocketV4)(int32_t) = nullptr;
    int32_t (*getSocketV6)(int32_t) = nullptr;
    char* (*getConfig)(int32_t) = nullptr;
    char* (*version)() = nullptr;
};

static WireGuardApi api;
static bool apiAttempted = false;

static bool loadSymbol(void** destination, const char* name) {
    *destination = dlsym(api.library, name);
    return *destination != nullptr;
}

static bool loadApi() {
    if (apiAttempted) return api.library != nullptr && api.turnOn != nullptr;
    apiAttempted = true;
    // System.loadLibrary("wg-go") has already loaded this library in the app
    // namespace. dlopen returns the same handle and also works after a fresh
    // service process start.
    api.library = dlopen("libwg-go.so", RTLD_NOW | RTLD_LOCAL);
    if (api.library == nullptr) return false;
    bool ok = true;
    ok = loadSymbol(reinterpret_cast<void**>(&api.turnOn), "wgTurnOn") && ok;
    ok = loadSymbol(reinterpret_cast<void**>(&api.turnOff), "wgTurnOff") && ok;
    ok = loadSymbol(reinterpret_cast<void**>(&api.getSocketV4), "wgGetSocketV4") && ok;
    ok = loadSymbol(reinterpret_cast<void**>(&api.getSocketV6), "wgGetSocketV6") && ok;
    ok = loadSymbol(reinterpret_cast<void**>(&api.getConfig), "wgGetConfig") && ok;
    ok = loadSymbol(reinterpret_cast<void**>(&api.version), "wgVersion") && ok;
    if (!ok) {
        dlclose(api.library);
        api.library = nullptr;
    }
    return ok;
}

static GoString toGoString(JNIEnv* env, jstring value, const char** chars) {
    *chars = value == nullptr ? nullptr : env->GetStringUTFChars(value, nullptr);
    return GoString{*chars, *chars == nullptr ? 0L : static_cast<long>(env->GetStringUTFLength(value))};
}

static void releaseString(JNIEnv* env, jstring value, const char* chars) {
    if (value != nullptr && chars != nullptr) env->ReleaseStringUTFChars(value, chars);
}

extern "C" JNIEXPORT jint JNICALL
Java_com_esmairo_vpnclient_WireGuardNative_turnOn(
        JNIEnv* env, jclass, jstring interfaceName, jint tunFd, jstring settings) {
    // Kotlin has detached ownership from ParcelFileDescriptor before this
    // call. If we cannot enter WireGuard's Go entry point, close the fd here.
    // Once wgTurnOn is invoked it owns the fd on both success and error paths;
    // closing it again in this wrapper would risk closing a reused descriptor.
    if (!loadApi()) {
        if (tunFd >= 0) close(tunFd);
        return -1;
    }
    const char* nameChars = nullptr;
    const char* settingsChars = nullptr;
    GoString name = toGoString(env, interfaceName, &nameChars);
    GoString config = toGoString(env, settings, &settingsChars);
    if (nameChars == nullptr || settingsChars == nullptr) {
        releaseString(env, interfaceName, nameChars);
        releaseString(env, settings, settingsChars);
        if (tunFd >= 0) close(tunFd);
        return -1;
    }
    jint result = api.turnOn(name, static_cast<int32_t>(tunFd), config);
    releaseString(env, interfaceName, nameChars);
    releaseString(env, settings, settingsChars);
    return result;
}

extern "C" JNIEXPORT void JNICALL
Java_com_esmairo_vpnclient_WireGuardNative_turnOff(JNIEnv*, jclass, jint handle) {
    if (loadApi() && api.turnOff != nullptr) api.turnOff(static_cast<int32_t>(handle));
}

extern "C" JNIEXPORT jint JNICALL
Java_com_esmairo_vpnclient_WireGuardNative_getSocketV4(JNIEnv*, jclass, jint handle) {
    return loadApi() && api.getSocketV4 != nullptr ? api.getSocketV4(handle) : -1;
}

extern "C" JNIEXPORT jint JNICALL
Java_com_esmairo_vpnclient_WireGuardNative_getSocketV6(JNIEnv*, jclass, jint handle) {
    return loadApi() && api.getSocketV6 != nullptr ? api.getSocketV6(handle) : -1;
}

static jstring copyAndFree(JNIEnv* env, char* value) {
    if (value == nullptr) return nullptr;
    jstring result = env->NewStringUTF(value);
    free(value);
    return result;
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_esmairo_vpnclient_WireGuardNative_getConfig(JNIEnv* env, jclass, jint handle) {
    if (!loadApi() || api.getConfig == nullptr) return nullptr;
    return copyAndFree(env, api.getConfig(static_cast<int32_t>(handle)));
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_esmairo_vpnclient_WireGuardNative_version(JNIEnv* env, jclass) {
    if (!loadApi() || api.version == nullptr) return nullptr;
    return copyAndFree(env, api.version());
}
