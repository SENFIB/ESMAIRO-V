cmake_minimum_required(VERSION 3.22.1)
project(esmairo_wireguard LANGUAGES CXX)

add_library(esmairo_wireguard SHARED wireguard_jni.cpp)
target_compile_features(esmairo_wireguard PRIVATE cxx_std_17)
target_link_libraries(esmairo_wireguard PRIVATE dl)
