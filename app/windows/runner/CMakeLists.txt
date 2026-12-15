cmake_minimum_required(VERSION 3.14)
set(CMAKE_CXX_STANDARD 17)

# Flutter repo root is provided by the Flutter tool at configure time.
set(EPHEMERAL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/ephemeral")

# Configure the build with the Flutter tool.
function(application_settings)
  set(EPHEMERAL_DIR "${CMAKE_CURRENT_SOURCE_DIR}/ephemeral" PARENT_SCOPE)
endfunction()

add_subdirectory("${EPHEMERAL_DIR}" "${CMAKE_CURRENT_BINARY_DIR}/ephemeral")

set(WRAPPER_DIR "${EPHEMERAL_DIR}/cpp_client_wrapper")
target_include_directories(${WRAPPER_DIR} INTERFACE "${WRAPPER_DIR}")

# --- ESMAIRO-V: include the native VPN engine from native/windows ---
set(ESMAIRO_NATIVE "${CMAKE_SOURCE_DIR}/../../native/windows")
add_library(esmairo_vpn_engine STATIC
  "${ESMAIRO_NATIVE}/wintun_engine.cpp")


add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "run_loop.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "Runner.rc"
  "${FLUTTER_MANAGER_APP_JSON}"
  "${WRAPPER_DIR}/flutter_window_controller.cpp"
  "${ESMAIRO_NATIVE}/vpn_plugin.cc"
)

target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE esmairo_vpn_engine fwpuclnt iphlpapi ws2_32)
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}/../..")
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")
