#!/usr/bin/env bash
set -euo pipefail

OS="$(uname -s)"
if [ "$OS" = "Darwin" ]; then
    BACKEND="metal"
elif [ "$OS" = "Linux" ]; then
    BACKEND="vulkan"
else
    echo "Unsupported OS: $OS (use build.bat on Windows)." >&2
    exit 1
fi
CONFIG="release"

for arg in "$@"; do
    case "$arg" in
        metal|METAL) BACKEND="metal" ;;
        vulkan|VULKAN) BACKEND="vulkan" ;;
        debug|DEBUG) CONFIG="debug" ;;
        release|RELEASE) CONFIG="release" ;;
        -h|--help)
            echo "Usage: ./build.sh [metal|vulkan] [release|debug]"
            echo "  Default: metal release on macOS, vulkan release on Linux"
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            echo "Usage: ./build.sh [metal|vulkan] [release|debug]" >&2
            exit 1
            ;;
    esac
done

if [ "$BACKEND" = "metal" ] && [ "$OS" != "Darwin" ]; then
    echo "The Metal backend is only available on macOS." >&2
    exit 1
fi

if [ ! -f "submodules/zest/zest.h" ] || [ ! -f "submodules/imgui/imgui.cpp" ]; then
    echo "Missing submodules. Run: git submodule update --init --recursive" >&2
    exit 1
fi

BUILD_DIR="build"
OBJ_DIR="$BUILD_DIR/obj"
mkdir -p "$OBJ_DIR"

if [ "$CONFIG" = "debug" ]; then
    BUILD_FLAGS=(-g -O0)
else
    BUILD_FLAGS=(-O2 -DNDEBUG)
fi

COMMON_INCLUDES=(
    -Isrc
    -Isubmodules/zest
    -Isubmodules/imgui
    -Isubmodules/imgui/backends
)

# Find SDL2 flags
SDL2_CFLAGS=()
SDL2_LIBS=()
if command -v sdl2-config >/dev/null 2>&1; then
    read -r -a SDL2_CFLAGS <<< "$(sdl2-config --cflags)"
    read -r -a SDL2_LIBS <<< "$(sdl2-config --libs)"
elif command -v pkg-config >/dev/null 2>&1 && pkg-config --exists sdl2; then
    read -r -a SDL2_CFLAGS <<< "$(pkg-config --cflags sdl2)"
    read -r -a SDL2_LIBS <<< "$(pkg-config --libs sdl2)"
elif [ "$OS" = "Darwin" ]; then
    BREW_PREFIX="${HOMEBREW_PREFIX:-/opt/homebrew}"
    if [ -f "$BREW_PREFIX/include/SDL2/SDL.h" ]; then
        SDL2_CFLAGS=(-I"$BREW_PREFIX/include/SDL2")
        SDL2_LIBS=(-L"$BREW_PREFIX/lib" -lSDL2)
    elif [ -f "/usr/local/include/SDL2/SDL.h" ]; then
        SDL2_CFLAGS=(-I/usr/local/include/SDL2)
        SDL2_LIBS=(-L/usr/local/lib -lSDL2)
    fi
fi

if [ "${#SDL2_LIBS[@]}" -eq 0 ]; then
    echo "SDL2 not found. On macOS run: brew install sdl2. On Linux install libsdl2-dev." >&2
    exit 1
fi

find_prefix_with_file() {
    local rel_path="$1"
    shift
    for prefix in "$@"; do
        if [ -n "$prefix" ] && [ -e "$prefix/$rel_path" ]; then
            echo "$prefix"
            return 0
        fi
    done
    return 1
}

find_lib_dir() {
    local base_name="$1"
    shift
    for prefix in "$@"; do
        if [ -n "$prefix" ]; then
            if [ -f "$prefix/lib/lib${base_name}.a" ] || [ -f "$prefix/lib/lib${base_name}.dylib" ] || [ -f "$prefix/lib/lib${base_name}.so" ]; then
                echo "$prefix/lib"
                return 0
            fi
        fi
    done
    return 1
}

find_lib_file() {
    local dir="$1"
    local base="$2"
    if [ -f "$dir/lib${base}.a" ]; then
        echo "$dir/lib${base}.a"
    elif [ -f "$dir/lib${base}.dylib" ]; then
        echo "$dir/lib${base}.dylib"
    else
        echo "-l${base}"
    fi
}

CPP_SOURCES=(
    src/main.cpp
    submodules/zest/implementations/impl_imgui.cpp
    submodules/imgui/imgui.cpp
    submodules/imgui/imgui_draw.cpp
    submodules/imgui/imgui_tables.cpp
    submodules/imgui/imgui_widgets.cpp
    submodules/imgui/backends/imgui_impl_sdl2.cpp
)

BACKEND_DEFINES=()
BACKEND_INCLUDES=()
BACKEND_LIBS=()
ZEST_EXTRA_FLAGS=()
PLATFORM_FLAGS=()

if [ "$OS" = "Darwin" ]; then
    CXX="${CXX:-clang++}"
    BREW_PREFIX="${HOMEBREW_PREFIX:-/opt/homebrew}"
    SEARCH_PREFIXES=("${VULKAN_SDK:-}" "$BREW_PREFIX" "/usr/local")

    if [ "$BACKEND" = "metal" ]; then
        SPIRV_CROSS_PREFIX="$(find_prefix_with_file "include/spirv_cross/spirv_cross_c.h" "${SEARCH_PREFIXES[@]}" || true)"
        SPIRV_CROSS_LIB_DIR="$(find_lib_dir "spirv-cross-c" "${SEARCH_PREFIXES[@]}" || true)"
        SHADERC_PREFIX="$(find_prefix_with_file "include/shaderc/shaderc.h" "${SEARCH_PREFIXES[@]}" || true)"
        SHADERC_LIB_DIR="$(find_lib_dir "shaderc_combined" "${SEARCH_PREFIXES[@]}" || true)"

        if [ -z "$SPIRV_CROSS_PREFIX" ] || [ -z "$SPIRV_CROSS_LIB_DIR" ]; then
            echo "SPIRV-Cross not found. Install the Vulkan SDK (set VULKAN_SDK) or run: brew install spirv-cross shaderc" >&2
            exit 1
        fi
        if [ -z "$SHADERC_PREFIX" ] || [ -z "$SHADERC_LIB_DIR" ]; then
            echo "shaderc not found. Install the Vulkan SDK (set VULKAN_SDK) or run: brew install spirv-cross shaderc" >&2
            exit 1
        fi

        MIN_MACOS="15.0"
        case "$SPIRV_CROSS_LIB_DIR:$SHADERC_LIB_DIR" in
            *"$BREW_PREFIX/"*)
                MACOS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
                if [ "$MACOS_MAJOR" -gt 15 ]; then
                    MIN_MACOS="${MACOS_MAJOR}.0"
                fi
                ;;
        esac

        PLATFORM_FLAGS=(-mmacosx-version-min="$MIN_MACOS")
        BACKEND_DEFINES=(-DZEST_ENABLE_METAL)
        BACKEND_INCLUDES=(-I"$SPIRV_CROSS_PREFIX/include" -I"$SHADERC_PREFIX/include")
        ZEST_EXTRA_FLAGS=(-x objective-c++ -fno-objc-arc)
        BACKEND_LIBS=(
            -framework Metal
            -framework QuartzCore
            -framework Foundation
            "$(find_lib_file "$SPIRV_CROSS_LIB_DIR" spirv-cross-c)"
            "$(find_lib_file "$SPIRV_CROSS_LIB_DIR" spirv-cross-msl)"
            "$(find_lib_file "$SPIRV_CROSS_LIB_DIR" spirv-cross-hlsl)"
            "$(find_lib_file "$SPIRV_CROSS_LIB_DIR" spirv-cross-cpp)"
            "$(find_lib_file "$SPIRV_CROSS_LIB_DIR" spirv-cross-reflect)"
            "$(find_lib_file "$SPIRV_CROSS_LIB_DIR" spirv-cross-glsl)"
            "$(find_lib_file "$SPIRV_CROSS_LIB_DIR" spirv-cross-core)"
            "$(find_lib_file "$SHADERC_LIB_DIR" shaderc_combined)"
        )
    else
        VULKAN_PREFIX="$(find_prefix_with_file "include/vulkan/vulkan.h" "${SEARCH_PREFIXES[@]}" || true)"
        VULKAN_LIB_DIR="$(find_lib_dir "vulkan" "${SEARCH_PREFIXES[@]}" || true)"
        SHADERC_PREFIX="$(find_prefix_with_file "include/shaderc/shaderc.h" "${SEARCH_PREFIXES[@]}" || true)"
        SHADERC_LIB_DIR="$(find_lib_dir "shaderc_combined" "${SEARCH_PREFIXES[@]}" || true)"

        if [ -z "$VULKAN_PREFIX" ] || [ -z "$VULKAN_LIB_DIR" ]; then
            echo "Vulkan not found. Install the Vulkan SDK (set VULKAN_SDK) or run: brew install vulkan-loader vulkan-headers molten-vk shaderc" >&2
            exit 1
        fi
        if [ -z "$SHADERC_PREFIX" ] || [ -z "$SHADERC_LIB_DIR" ]; then
            echo "shaderc not found. Install the Vulkan SDK (set VULKAN_SDK) or run: brew install shaderc" >&2
            exit 1
        fi

        BACKEND_DEFINES=(-DZEST_ENABLE_VULKAN -DVK_USE_PLATFORM_MACOS_MVK)
        BACKEND_INCLUDES=(-I"$VULKAN_PREFIX/include" -I"$SHADERC_PREFIX/include")
        BACKEND_LIBS=(
            "$(find_lib_file "$VULKAN_LIB_DIR" vulkan)"
            -Wl,-rpath,"$VULKAN_LIB_DIR"
            "$(find_lib_file "$SHADERC_LIB_DIR" shaderc_combined)"
            -framework AppKit
            -framework QuartzCore
        )
    fi
else
    CXX="${CXX:-c++}"
    BACKEND_DEFINES=(-DZEST_ENABLE_VULKAN)

    if [ -n "${VULKAN_SDK:-}" ] && [ -f "$VULKAN_SDK/include/vulkan/vulkan.h" ]; then
        BACKEND_INCLUDES+=(-I"$VULKAN_SDK/include")
        BACKEND_LIBS+=(-L"$VULKAN_SDK/lib" -Wl,-rpath,"$VULKAN_SDK/lib" -lvulkan)
    elif command -v pkg-config >/dev/null 2>&1 && pkg-config --exists vulkan; then
        read -r -a VK_CFLAGS <<< "$(pkg-config --cflags vulkan)"
        read -r -a VK_LIBS <<< "$(pkg-config --libs vulkan)"
        BACKEND_INCLUDES+=(${VK_CFLAGS[@]+"${VK_CFLAGS[@]}"})
        BACKEND_LIBS+=(${VK_LIBS[@]+"${VK_LIBS[@]}"})
    else
        BACKEND_LIBS+=(-lvulkan)
    fi

    if [ -n "${VULKAN_SDK:-}" ] && [ -f "$VULKAN_SDK/lib/libshaderc_combined.a" ]; then
        BACKEND_INCLUDES+=(-I"$VULKAN_SDK/include")
        BACKEND_LIBS+=(-L"$VULKAN_SDK/lib" -lshaderc_combined)
    elif command -v pkg-config >/dev/null 2>&1 && pkg-config --exists shaderc; then
        read -r -a SHADERC_CFLAGS <<< "$(pkg-config --cflags shaderc)"
        read -r -a SHADERC_LIBS <<< "$(pkg-config --libs shaderc)"
        BACKEND_INCLUDES+=(${SHADERC_CFLAGS[@]+"${SHADERC_CFLAGS[@]}"})
        BACKEND_LIBS+=(${SHADERC_LIBS[@]+"${SHADERC_LIBS[@]}"})
    else
        BACKEND_LIBS+=(-lshaderc_combined -lglslang -lSPIRV -lglslang-default-resource-limits -lSPIRV-Tools-opt -lSPIRV-Tools)
    fi

    BACKEND_LIBS+=(-lm -ldl -lpthread)
fi

echo "Building zest-template ($BACKEND, $CONFIG)..."

OBJECTS=()

ZEST_OBJ="$OBJ_DIR/zest.o"
"$CXX" -std=c++17 ${PLATFORM_FLAGS[@]+"${PLATFORM_FLAGS[@]}"} ${ZEST_EXTRA_FLAGS[@]+"${ZEST_EXTRA_FLAGS[@]}"} "${BUILD_FLAGS[@]}" \
    "${BACKEND_DEFINES[@]}" \
    "${COMMON_INCLUDES[@]}" \
    ${BACKEND_INCLUDES[@]+"${BACKEND_INCLUDES[@]}"} \
    ${SDL2_CFLAGS[@]+"${SDL2_CFLAGS[@]}"} \
    -c src/zest.cpp -o "$ZEST_OBJ"
OBJECTS+=("$ZEST_OBJ")

for src in "${CPP_SOURCES[@]}"; do
    base="$(basename "$src" .cpp)"
    obj="$OBJ_DIR/${base}.o"
    "$CXX" -std=c++17 ${PLATFORM_FLAGS[@]+"${PLATFORM_FLAGS[@]}"} "${BUILD_FLAGS[@]}" \
        -DIMGUI_USER_CONFIG="\"zest_imconfig.h\"" \
        "${BACKEND_DEFINES[@]}" \
        "${COMMON_INCLUDES[@]}" \
        ${BACKEND_INCLUDES[@]+"${BACKEND_INCLUDES[@]}"} \
        ${SDL2_CFLAGS[@]+"${SDL2_CFLAGS[@]}"} \
        -c "$src" -o "$obj"
    OBJECTS+=("$obj")
done

"$CXX" ${PLATFORM_FLAGS[@]+"${PLATFORM_FLAGS[@]}"} "${OBJECTS[@]}" -o "$BUILD_DIR/zest-template" \
    "${BACKEND_LIBS[@]}" \
    "${SDL2_LIBS[@]}"

echo "Built $BUILD_DIR/zest-template"
