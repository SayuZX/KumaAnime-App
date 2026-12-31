cmake_minimum_required(VERSION 3.22.1)
project("kuma_security" C ASM)

add_library(nova_patch SHARED nova_patch.c hdiff/patch.c)
target_compile_definitions(nova_patch PRIVATE _IS_USED_MULTITHREAD=0 _FILE_OFFSET_BITS=64 NDEBUG)
target_compile_options(nova_patch PRIVATE -O2 -fvisibility=hidden -ffunction-sections -fdata-sections)
target_link_options(nova_patch PRIVATE -Wl,--gc-sections -Wl,-z,max-page-size=16384)
target_link_libraries(nova_patch PRIVATE log)

enable_language(CXX)
add_subdirectory(spatial)

add_library(kuma_security SHARED
    kuma_security.c
    kuma_asm.S
)

# Dart FFI lookup does not create a linker reference.
add_custom_command(TARGET kuma_security POST_BUILD
    COMMAND ${CMAKE_COMMAND} -DNM=${CMAKE_NM} -DLIB=$<TARGET_FILE:kuma_security>
            -P ${CMAKE_CURRENT_SOURCE_DIR}/verify_startup.cmake
    VERBATIM)

find_library(log-lib log)

target_link_libraries(kuma_security
    ${log-lib}
)

target_compile_options(kuma_security PRIVATE
    -fvisibility=hidden
    -ffunction-sections
    -fdata-sections
    -O2
)
