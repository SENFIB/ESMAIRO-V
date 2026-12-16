cmake_minimum_required(VERSION 3.14)
set(PLUGIN_NAME "esmairo_windows_vpn_plugin")
# Flutter configures this plugin from the app's Windows build tree. Resolve
# native sources from the app root rather than the plugin symlink path, which
# differs between local builds and GitHub Actions.
set(ESMAIRO_NATIVE "${CMAKE_SOURCE_DIR}/../../native/windows")

add_library(${PLUGIN_NAME} SHARED
  "${ESMAIRO_NATIVE}/vpn_plugin.cc"
  "${ESMAIRO_NATIVE}/wintun_engine.cpp"
)
apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_link_libraries(${PLUGIN_NAME} PRIVATE
  flutter
  flutter_wrapper_plugin
  fwpuclnt
  iphlpapi
  ws2_32
)
target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include"
)
target_include_directories(${PLUGIN_NAME} PRIVATE "${ESMAIRO_NATIVE}")

# Keep the engine executable import library available to the plugin.
set(esmairo_windows_vpn_bundled_libraries "" PARENT_SCOPE)
