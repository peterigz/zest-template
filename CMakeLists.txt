cmake_minimum_required(VERSION 3.14 FATAL_ERROR)

set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

project(ZestTemplate)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)

if(MSVC)
    add_compile_definitions(_CRT_SECURE_NO_WARNINGS)
endif()

set(ZEST_DIR "${CMAKE_CURRENT_SOURCE_DIR}/submodules/zest" CACHE PATH "Path to the Zest library")
set(IMGUI_DIR "${CMAKE_CURRENT_SOURCE_DIR}/submodules/imgui" CACHE PATH "Path to Dear ImGui")

if(NOT EXISTS "${ZEST_DIR}/CMakeLists.txt")
    message(FATAL_ERROR "Zest not found at ${ZEST_DIR}. Run 'git submodule update --init --recursive'.")
endif()
if(NOT EXISTS "${IMGUI_DIR}/imgui.cpp")
    message(FATAL_ERROR "Dear ImGui not found at ${IMGUI_DIR}. Run 'git submodule update --init --recursive'.")
endif()

add_subdirectory("${ZEST_DIR}" "${CMAKE_BINARY_DIR}/zest")
include("${ZEST_DIR}/cmake/ZestSDL2.cmake")

if(NOT SDL2_FOUND)
    message(FATAL_ERROR "SDL2 not found. On Windows, select SDL when installing the Vulkan SDK or let CMake download it; on macOS run 'brew install sdl2'; on Linux install libsdl2-dev.")
endif()

set(IMGUI_SOURCES
    "${IMGUI_DIR}/imgui.cpp"
    "${IMGUI_DIR}/imgui_draw.cpp"
    "${IMGUI_DIR}/imgui_tables.cpp"
    "${IMGUI_DIR}/imgui_widgets.cpp"
    "${IMGUI_DIR}/backends/imgui_impl_sdl2.cpp"
)
source_group("ImGui" FILES ${IMGUI_SOURCES})

add_executable(zest-template
    src/main.cpp
    src/zest.cpp
    src/zest_imconfig.h
    "${ZEST_DIR}/implementations/impl_imgui.cpp"
    ${IMGUI_SOURCES}
)

target_include_directories(zest-template PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${IMGUI_DIR}"
    "${IMGUI_DIR}/backends"
    ${SDL2_INCLUDE_DIRS}
)

target_compile_definitions(zest-template PRIVATE
    IMGUI_USER_CONFIG="zest_imconfig.h"
)

target_link_libraries(zest-template PRIVATE
    zest-interface
    ${SDL2_LIBRARIES}
)

set_target_properties(zest-template PROPERTIES
    VS_DEBUGGER_WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
    XCODE_GENERATE_SCHEME TRUE
    XCODE_SCHEME_WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
)

zest_ignore_sdl2main_crt(zest-template)
zest_copy_d3d12_runtime(zest-template)
zest_copy_sdl2_runtime(zest-template)
zest_metal_implementation_source(zest-template "${CMAKE_CURRENT_SOURCE_DIR}/src/zest.cpp")
