# Zest Template

A minimal starter project for [Zest](https://github.com/peterigz/zest) with SDL2 and [Dear ImGui](https://github.com/ocornut/imgui) (`docking` branch). It opens a blank window with an empty dockable ImGui window, ready to build on with CMake or a single-command build script (`build.bat` / `build.sh`).

For full rendering samples (PBR, deferred shading, shadow mapping, compute, Slang, TimelineFX), see [zest-examples](https://github.com/peterigz/zest-examples).

## Getting Started

Click **Use this template** on GitHub to create your own repository, then clone it with submodules:

```bash
git clone --recursive https://github.com/<you>/<your-repo>.git
cd <your-repo>
```

If you already cloned without `--recursive`:

```bash
git submodule update --init --recursive
```

## Prerequisites

- **Windows:** Visual Studio 2022 (or MSVC Build Tools) with the C++ desktop workload.
  - **D3D12** builds need no extra SDK: CMake (and `build.bat d3d12`) automatically downloads the D3D12 Agility SDK, DXC, and SDL2.
  - **Vulkan** builds need the [Vulkan SDK](https://vulkan.lunarg.com/) (select SDL during install, or let CMake / `build.bat` download SDL2 automatically).
- **macOS (macOS 15+):** Xcode Command Line Tools (`xcode-select --install`), plus either:
  - `brew install sdl2 spirv-cross shaderc` (Metal only), or
  - `brew install sdl2 vulkan-loader vulkan-headers molten-vk shaderc spirv-cross` (Metal and Vulkan), or
  - the [Vulkan SDK](https://vulkan.lunarg.com/) with `VULKAN_SDK` set and `brew install sdl2`.
- **Linux (Debian / Ubuntu):**
  ```bash
  sudo apt-get install build-essential cmake pkg-config libvulkan-dev libsdl2-dev libshaderc-dev glslang-dev spirv-tools
  ```

## Building with CMake

```bash
cmake -B build
cmake --build build --config Release
```

Run the executable:

- Windows: `build\Release\zest-template.exe`
- macOS / Linux: `./build/zest-template`

## Building without CMake

### Windows (`build.bat`)

```bat
build.bat                :: Vulkan (Release), uses %VULKAN_SDK%
build.bat d3d12          :: D3D12 (Release), fetches Agility SDK, DXC, and SDL2 into build\_deps
build.bat d3d12 debug    :: D3D12 (Debug)
build.bat vulkan debug   :: Vulkan (Debug, requires Vulkan SDK debug shader libs)
```

Run `build\zest-template.exe`.

### macOS and Linux (`build.sh`)

```bash
./build.sh               # Metal (Release) on macOS, Vulkan (Release) on Linux
./build.sh debug         # Debug build for the default backend
./build.sh vulkan        # Vulkan (Release) on macOS or Linux
./build.sh metal debug   # Metal (Debug) on macOS
```

Run `./build/zest-template`.

## Command-line Options

- `--d3d12`, `--metal`, `--vulkan` — select a specific backend (defaults to D3D12 on Windows, Metal on macOS, Vulkan on Linux, with fallback to Vulkan when compiled in).
- `--validate` — enable backend validation layers and exit with code 1 on any validation error.
- `--validate-sync` — enable extended validation (Vulkan synchronisation validation, D3D12 GPU-based validation, or Metal shader validation).
- `--frames N` — exit cleanly after `N` frames.

## Project Layout

- `src/main.cpp` — SDL2 window setup, backend selection, Dear ImGui initialisation, and main loop.
- `src/zest.cpp` — single translation unit that compiles the Zest implementation (`#define ZEST_IMPLEMENTATION`).
- `src/zest_imconfig.h` — Dear ImGui configuration (`ImDrawIdx unsigned int` for Zest's 32-bit index buffers).
- `submodules/zest` — Zest rendering library.
- `submodules/imgui` — Dear ImGui (`docking` branch).
