cmake_minimum_required(VERSION 3.5.0)
project(embed_probe)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

include_directories(
    ${NATIVERENDER_ROOT_PATH}
    ${NATIVERENDER_ROOT_PATH}/include
    ${NATIVERENDER_ROOT_PATH}/include/python3.12
)

find_library(ACE_NAPI_LIB libace_napi.z.so)
find_library(HILOG_LIB libhilog_ndk.z.so)

add_library(entry SHARED napi_init.cpp mslite_ocr.cpp)
set_source_files_properties(mslite_ocr.cpp PROPERTIES COMPILE_OPTIONS "-O3")
target_link_libraries(entry PUBLIC ${ACE_NAPI_LIB} ${HILOG_LIB} dl)
