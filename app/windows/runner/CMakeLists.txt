cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

set(ESMAIRO_NATIVE "${CMAKE_SOURCE_DIR}/../../native/windows")

add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "${ESMAIRO_NATIVE}/ras_engine.cpp"
  "${ESMAIRO_NATIVE}/openvpn_process_engine.cpp"
  "${ESMAIRO_NATIVE}/route_policy.cpp"
  "${ESMAIRO_NATIVE}/wfp_policy.cpp"
  "${ESMAIRO_NATIVE}/vpn_plugin.cc"
  "runner.exe.manifest"
)

apply_standard_settings(${BINARY_NAME})
target_compile_definitions(${BINARY_NAME} PRIVATE
  "NOMINMAX"
  "WIN32_LEAN_AND_MEAN"
  "_WIN32_WINNT=0x0A00"
  "FLUTTER_VERSION=\"${FLUTTER_VERSION}\""
  "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}"
  "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}"
  "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}"
  "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}"
)

target_include_directories(${BINARY_NAME} PRIVATE
  "${CMAKE_SOURCE_DIR}"
  "${ESMAIRO_NATIVE}"
)
set_target_properties(${BINARY_NAME} PROPERTIES
  LINK_FLAGS "/MANIFESTUAC:\"level='requireAdministrator' uiAccess='false'\""
)
target_link_libraries(${BINARY_NAME} PRIVATE
  flutter
  flutter_wrapper_app
  flutter_wrapper_plugin
  dwmapi.lib
  shell32.lib
  version.lib
  rasapi32.lib
  iphlpapi.lib
  advapi32.lib
  ws2_32.lib
  fwpuclnt.lib
  rpcrt4.lib
)
add_dependencies(${BINARY_NAME} flutter_assemble)

add_executable(ras_engine_tests
  "${ESMAIRO_NATIVE}/ras_engine.cpp"
  "${ESMAIRO_NATIVE}/route_policy.cpp"
  "${ESMAIRO_NATIVE}/tests/ras_engine_test.cpp"
)
apply_standard_settings(ras_engine_tests)
target_compile_definitions(ras_engine_tests PRIVATE
  "NOMINMAX"
  "WIN32_LEAN_AND_MEAN"
  "_WIN32_WINNT=0x0A00"
)
target_include_directories(ras_engine_tests PRIVATE "${ESMAIRO_NATIVE}")
target_link_libraries(ras_engine_tests PRIVATE
  rasapi32.lib
  iphlpapi.lib
  advapi32.lib
  ws2_32.lib
)

add_executable(route_policy_tests
  "${ESMAIRO_NATIVE}/route_policy.cpp"
  "${ESMAIRO_NATIVE}/tests/route_policy_test.cpp"
)
apply_standard_settings(route_policy_tests)
target_compile_definitions(route_policy_tests PRIVATE
  "NOMINMAX"
  "WIN32_LEAN_AND_MEAN"
  "_WIN32_WINNT=0x0A00"
)
target_include_directories(route_policy_tests PRIVATE "${ESMAIRO_NATIVE}")
target_link_libraries(route_policy_tests PRIVATE
  rasapi32.lib
  iphlpapi.lib
  advapi32.lib
  ws2_32.lib
)

add_executable(wfp_policy_tests
  "${ESMAIRO_NATIVE}/wfp_policy.cpp"
  "${ESMAIRO_NATIVE}/route_policy.cpp"
  "${ESMAIRO_NATIVE}/tests/wfp_policy_test.cpp"
)
apply_standard_settings(wfp_policy_tests)
target_compile_definitions(wfp_policy_tests PRIVATE
  "NOMINMAX"
  "WIN32_LEAN_AND_MEAN"
  "_WIN32_WINNT=0x0A00"
)
target_include_directories(wfp_policy_tests PRIVATE "${ESMAIRO_NATIVE}")
target_link_libraries(wfp_policy_tests PRIVATE
  rasapi32.lib
  iphlpapi.lib
  advapi32.lib
  ws2_32.lib
  fwpuclnt.lib
  rpcrt4.lib
)

add_executable(window_routing_tests
  "${ESMAIRO_NATIVE}/tests/window_routing_test.cpp"
)
apply_standard_settings(window_routing_tests)
target_compile_definitions(window_routing_tests PRIVATE
  "NOMINMAX"
  "WIN32_LEAN_AND_MEAN"
  "_WIN32_WINNT=0x0A00"
)
target_link_libraries(window_routing_tests PRIVATE user32.lib)

add_executable(state_event_buffer_tests
  "${ESMAIRO_NATIVE}/tests/state_event_buffer_test.cpp"
)
apply_standard_settings(state_event_buffer_tests)
target_compile_definitions(state_event_buffer_tests PRIVATE
  "NOMINMAX"
  "WIN32_LEAN_AND_MEAN"
  "_WIN32_WINNT=0x0A00"
)
target_include_directories(state_event_buffer_tests PRIVATE "${ESMAIRO_NATIVE}")

add_executable(esmairo_v_cleanup
  "${ESMAIRO_NATIVE}/ras_engine.cpp"
  "${ESMAIRO_NATIVE}/wfp_policy.cpp"
  "${ESMAIRO_NATIVE}/route_policy.cpp"
  "${ESMAIRO_NATIVE}/wfp_cleanup.cpp"
)
apply_standard_settings(esmairo_v_cleanup)
target_compile_definitions(esmairo_v_cleanup PRIVATE
  "NOMINMAX"
  "WIN32_LEAN_AND_MEAN"
  "_WIN32_WINNT=0x0A00"
)
target_include_directories(esmairo_v_cleanup PRIVATE "${ESMAIRO_NATIVE}")
target_link_libraries(esmairo_v_cleanup PRIVATE
  rasapi32.lib
  iphlpapi.lib
  advapi32.lib
  ws2_32.lib
  fwpuclnt.lib
  rpcrt4.lib
)
set_target_properties(esmairo_v_cleanup PROPERTIES
  LINK_FLAGS "/MANIFESTUAC:\"level='requireAdministrator' uiAccess='false'\""
)
install(TARGETS esmairo_v_cleanup
  RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime
)

add_dependencies(${BINARY_NAME}
  ras_engine_tests
  route_policy_tests
  wfp_policy_tests
  window_routing_tests
  state_event_buffer_tests
  esmairo_v_cleanup
)
add_test(NAME ras_engine_lifecycle COMMAND ras_engine_tests)
add_test(NAME route_policy_lifecycle COMMAND route_policy_tests)
add_test(NAME wfp_policy_lifecycle COMMAND wfp_policy_tests)
add_test(NAME window_routing_top_level COMMAND window_routing_tests)
add_test(NAME state_event_buffer_replay COMMAND state_event_buffer_tests)
