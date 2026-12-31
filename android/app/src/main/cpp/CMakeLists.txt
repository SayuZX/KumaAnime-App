cmake_minimum_required(VERSION 3.10)

project(kuma_security C ASM)

enable_language(ASM)
add_library(nova_patch SHARED nova_patch.c hdiff/patch.c)
target_compile_definitions(nova_patch PRIVATE _IS_USED_MULTITHREAD=0 _FILE_OFFSET_BITS=64 NDEBUG)
target_compile_options(nova_patch PRIVATE -O2 -fvisibility=hidden -ffunction-sections -fdata-sections)
target_link_options(nova_patch PRIVATE -Wl,--gc-sections -Wl,-z,max-page-size=16384)
target_link_libraries(nova_patch PRIVATE log)

enable_language(CXX)
add_subdirectory(spatial)

add_library(kuma_security SHARED
    kuma_security.c
    kuma_asm.S)

# Dart FFI lookup does not create a linker reference.
add_custom_command(TARGET kuma_security POST_BUILD
    COMMAND ${CMAKE_COMMAND} -DNM=${CMAKE_NM} -DLIB=$<TARGET_FILE:kuma_security>
            -P ${CMAKE_CURRENT_SOURCE_DIR}/verify_startup.cmake
    VERBATIM)

target_compile_options(kuma_security PRIVATE
    -fvisibility=hidden
    -ffunction-sections
    -fdata-sections
    -O2)

# Strip all symbols on release builds so internals aren't exposed in a binary dump
set(CMAKE_C_FLAGS_RELEASE "${CMAKE_C_FLAGS_RELEASE} -s")
set(CMAKE_SHARED_LINKER_FLAGS_RELEASE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE} -Wl,--gc-sections -Wl,--strip-all")

if(CMAKE_BUILD_TYPE STREQUAL "Release")
    target_link_options(kuma_security PRIVATE -Wl,--strip-all)
endif()
