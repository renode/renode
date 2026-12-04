cmake_minimum_required(VERSION 3.12)
project(librenode_example C CXX)

set(ni_root ${CMAKE_CURRENT_LIST_DIR}/..)

include(${ni_root}/cmake/renode.cmake)
link_libraries(renode::renode pthread)

if(MINGW)
    # Windows loads an example host's C++ runtime DLLs from the first directory on PATH that has
    # them, and that copy can come from another toolchain and lack symbols the example host imports.
    string(APPEND CMAKE_EXE_LINKER_FLAGS " -static")
endif()

add_executable(librenode_example monitor.c)
add_executable(uart_example uart.c)
set(RENODE_API_TRANSPORT in_process)
add_subdirectory(${ni_root}/../external_control_client/lib ${CMAKE_CURRENT_BINARY_DIR}/renode_api)
# Builds each `*_host.cpp` file as an example host of its own.
file(GLOB host_sources CONFIGURE_DEPENDS ${CMAKE_CURRENT_LIST_DIR}/*_host.cpp)
foreach(source ${host_sources})
    get_filename_component(host ${source} NAME_WE)
    add_executable(${host} ${source})
    target_compile_features(${host} PRIVATE cxx_std_17)
    target_link_libraries(${host} PRIVATE renode_api)
endforeach()

set_target_properties(librenode_example PROPERTIES
    BUILD_RPATH_USE_ORIGIN TRUE
    INSTALL_RPATH "$ORIGIN"
)
