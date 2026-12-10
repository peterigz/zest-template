@echo off
setlocal enabledelayedexpansion

set "BACKEND=vulkan"
set "CONFIG=release"

:parse_args
if "%~1"=="" goto args_done
if /i "%~1"=="vulkan" (
    set "BACKEND=vulkan"
    shift
    goto parse_args
)
if /i "%~1"=="d3d12" (
    set "BACKEND=d3d12"
    shift
    goto parse_args
)
if /i "%~1"=="debug" (
    set "CONFIG=debug"
    shift
    goto parse_args
)
if /i "%~1"=="release" (
    set "CONFIG=release"
    shift
    goto parse_args
)
if /i "%~1"=="--help" goto help
if /i "%~1"=="-h" goto help
echo Unknown option: %~1
goto usage

:help
echo Usage: build.bat [vulkan^|d3d12] [release^|debug]
echo   Default: vulkan release
exit /b 0

:usage
echo Usage: build.bat [vulkan^|d3d12] [release^|debug]
echo   Default: vulkan release
exit /b 1

:args_done
if not exist "submodules\zest\zest.h" (
    echo Missing submodules\zest\zest.h. Run: git submodule update --init --recursive
    exit /b 1
)
if not exist "submodules\imgui\imgui.cpp" (
    echo Missing submodules\imgui\imgui.cpp. Run: git submodule update --init --recursive
    exit /b 1
)

where cl >nul 2>nul
if errorlevel 1 (
    set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
    if not exist "!VSWHERE!" (
        echo cl.exe not found on PATH and vswhere.exe was not found.
        echo Install Visual Studio with C++ build tools or run from an x64 Native Tools Command Prompt.
        exit /b 1
    )
    set "VS_PATH="
    for /f "usebackq delims=" %%i in (`"!VSWHERE!" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VS_PATH=%%i"
    if "!VS_PATH!"=="" (
        echo Visual Studio with x64 C++ build tools was not found.
        exit /b 1
    )
    call "!VS_PATH!\VC\Auxiliary\Build\vcvars64.bat" >nul
    if errorlevel 1 (
        echo Failed to initialise the Visual Studio build environment.
        exit /b 1
    )
)

set "BUILD_DIR=build"
set "OBJ_DIR=%BUILD_DIR%\obj"
set "DEPS_DIR=%BUILD_DIR%\_deps"
if not exist "%OBJ_DIR%" mkdir "%OBJ_DIR%"
if not exist "%DEPS_DIR%" mkdir "%DEPS_DIR%"

rem Locate SDL2: Vulkan SDK first, then SDL2_DIR, then download the official VC package
set "SDL2_INC="
set "SDL2_LIB_DIR="
set "SDL2_DLL="
if defined VULKAN_SDK (
    if exist "%VULKAN_SDK%\Include\SDL2\SDL.h" if exist "%VULKAN_SDK%\Lib\SDL2.lib" (
        set "SDL2_INC=%VULKAN_SDK%\Include\SDL2"
        set "SDL2_LIB_DIR=%VULKAN_SDK%\Lib"
        if exist "%VULKAN_SDK%\Bin\SDL2.dll" set "SDL2_DLL=%VULKAN_SDK%\Bin\SDL2.dll"
    )
)
if not defined SDL2_INC if defined SDL2_DIR (
    if exist "%SDL2_DIR%\include\SDL.h" (
        if exist "%SDL2_DIR%\lib\x64\SDL2.lib" (
            set "SDL2_INC=%SDL2_DIR%\include"
            set "SDL2_LIB_DIR=%SDL2_DIR%\lib\x64"
            if exist "%SDL2_DIR%\lib\x64\SDL2.dll" set "SDL2_DLL=%SDL2_DIR%\lib\x64\SDL2.dll"
        ) else if exist "%SDL2_DIR%\lib\SDL2.lib" (
            set "SDL2_INC=%SDL2_DIR%\include"
            set "SDL2_LIB_DIR=%SDL2_DIR%\lib"
            if exist "%SDL2_DIR%\lib\SDL2.dll" set "SDL2_DLL=%SDL2_DIR%\lib\SDL2.dll"
        )
    )
)
if not defined SDL2_INC (
    set "SDL2_VERSION=2.32.10"
    set "SDL2_PKG_DIR=%DEPS_DIR%\SDL2-!SDL2_VERSION!"
    if not exist "!SDL2_PKG_DIR!\include\SDL.h" (
        echo Downloading SDL2 !SDL2_VERSION!...
        curl.exe -fsSL -o "%DEPS_DIR%\SDL2-devel-!SDL2_VERSION!-VC.zip" "https://github.com/libsdl-org/SDL/releases/download/release-!SDL2_VERSION!/SDL2-devel-!SDL2_VERSION!-VC.zip"
        if errorlevel 1 (
            echo Failed to download SDL2. Set SDL2_DIR or select SDL when installing the Vulkan SDK.
            exit /b 1
        )
        tar.exe -xf "%DEPS_DIR%\SDL2-devel-!SDL2_VERSION!-VC.zip" -C "%DEPS_DIR%"
        if errorlevel 1 (
            echo Failed to extract SDL2 package.
            exit /b 1
        )
    )
    set "SDL2_INC=!SDL2_PKG_DIR!\include"
    set "SDL2_LIB_DIR=!SDL2_PKG_DIR!\lib\x64"
    set "SDL2_DLL=!SDL2_PKG_DIR!\lib\x64\SDL2.dll"
)

if /i "%CONFIG%"=="debug" (
    set "COMPILE_FLAGS=/Zi /Od /MDd"
    set "LINK_CONFIG_FLAGS=/DEBUG /NODEFAULTLIB:MSVCRT /ignore:4099"
) else (
    set "COMPILE_FLAGS=/O2 /MD /DNDEBUG"
    set "LINK_CONFIG_FLAGS=/ignore:4099"
)

set "BACKEND_DEFS="
set "BACKEND_INCS="
set "BACKEND_LIBPATHS="
set "BACKEND_LIBS="

if /i "%BACKEND%"=="vulkan" (
    if not defined VULKAN_SDK (
        echo VULKAN_SDK is not set. Install the Vulkan SDK or run: build.bat d3d12
        exit /b 1
    )
    if not exist "%VULKAN_SDK%\Include\vulkan\vulkan.h" (
        echo Vulkan headers not found in %VULKAN_SDK%\Include.
        exit /b 1
    )
    if /i "%CONFIG%"=="debug" (
        set "SHADERC_LIB=shaderc_combinedd.lib"
        if not exist "%VULKAN_SDK%\Lib\shaderc_combinedd.lib" (
            echo %VULKAN_SDK%\Lib\shaderc_combinedd.lib not found.
            echo Install the Vulkan SDK Debuggable Shader API Libraries component, or build Release with: build.bat
            exit /b 1
        )
    ) else (
        set "SHADERC_LIB=shaderc_combined.lib"
    )
    set "BACKEND_DEFS=/DZEST_ENABLE_VULKAN /DVK_USE_PLATFORM_WIN32_KHR"
    set "BACKEND_INCS=/I"%VULKAN_SDK%\Include""
    set "BACKEND_LIBPATHS=/LIBPATH:"%VULKAN_SDK%\Lib""
    set "BACKEND_LIBS=vulkan-1.lib !SHADERC_LIB!"
) else (
    set "AGILITY_VERSION=1.615.1"
    set "AGILITY_SDK_VERSION=615"
    set "AGILITY_DIR=%DEPS_DIR%\agility-!AGILITY_VERSION!"
    if not exist "!AGILITY_DIR!\build\native\bin\x64\D3D12Core.dll" (
        echo Downloading D3D12 Agility SDK !AGILITY_VERSION!...
        curl.exe -fsSL -o "%DEPS_DIR%\agility-!AGILITY_VERSION!.nupkg" "https://www.nuget.org/api/v2/package/Microsoft.Direct3D.D3D12/!AGILITY_VERSION!"
        if errorlevel 1 (
            echo Failed to download D3D12 Agility SDK.
            exit /b 1
        )
        if not exist "!AGILITY_DIR!" mkdir "!AGILITY_DIR!"
        tar.exe -xf "%DEPS_DIR%\agility-!AGILITY_VERSION!.nupkg" -C "!AGILITY_DIR!"
        if errorlevel 1 (
            echo Failed to extract D3D12 Agility SDK.
            exit /b 1
        )
    )
    set "DXC_VERSION=1.9.2609.5"
    set "DXC_DIR=%DEPS_DIR%\dxc-!DXC_VERSION!"
    if not exist "!DXC_DIR!\build\native\bin\x64\dxcompiler.dll" (
        echo Downloading DXC !DXC_VERSION!...
        curl.exe -fsSL -o "%DEPS_DIR%\dxc-!DXC_VERSION!.nupkg" "https://www.nuget.org/api/v2/package/Microsoft.Direct3D.DXC/!DXC_VERSION!"
        if errorlevel 1 (
            echo Failed to download DXC.
            exit /b 1
        )
        if not exist "!DXC_DIR!" mkdir "!DXC_DIR!"
        tar.exe -xf "%DEPS_DIR%\dxc-!DXC_VERSION!.nupkg" -C "!DXC_DIR!"
        if errorlevel 1 (
            echo Failed to extract DXC.
            exit /b 1
        )
    )
    set "BACKEND_DEFS=/DZEST_ENABLE_D3D12 /DZEST_D3D12_SDK_VERSION=!AGILITY_SDK_VERSION!"
    set "BACKEND_INCS=/I"!AGILITY_DIR!\build\native\include""
    set "BACKEND_LIBS=d3d12.lib dxgi.lib"
)

echo Building zest-template (%BACKEND%, %CONFIG%)...

cl.exe /nologo /std:c++17 /EHsc /MP %COMPILE_FLAGS% ^
    /D_CRT_SECURE_NO_WARNINGS ^
    /DIMGUI_USER_CONFIG=\"zest_imconfig.h\" ^
    %BACKEND_DEFS% ^
    %BACKEND_INCS% ^
    /I"src" ^
    /I"submodules\zest" ^
    /I"submodules\imgui" ^
    /I"submodules\imgui\backends" ^
    /I"%SDL2_INC%" ^
    /Fo"%OBJ_DIR%\\" ^
    /Fd"%OBJ_DIR%\\" ^
    /Fe"%BUILD_DIR%\zest-template.exe" ^
    src\main.cpp ^
    src\zest.cpp ^
    submodules\zest\implementations\impl_imgui.cpp ^
    submodules\imgui\imgui.cpp ^
    submodules\imgui\imgui_draw.cpp ^
    submodules\imgui\imgui_tables.cpp ^
    submodules\imgui\imgui_widgets.cpp ^
    submodules\imgui\backends\imgui_impl_sdl2.cpp ^
    /link /SUBSYSTEM:CONSOLE %LINK_CONFIG_FLAGS% %BACKEND_LIBPATHS% /LIBPATH:"%SDL2_LIB_DIR%" %BACKEND_LIBS% SDL2main.lib SDL2.lib user32.lib gdi32.lib shell32.lib

if errorlevel 1 (
    echo Build failed.
    exit /b 1
)

if defined SDL2_DLL if exist "%SDL2_DLL%" (
    copy /y "%SDL2_DLL%" "%BUILD_DIR%\" >nul
)

if /i "%BACKEND%"=="d3d12" (
    if not exist "%BUILD_DIR%\D3D12" mkdir "%BUILD_DIR%\D3D12"
    copy /y "!AGILITY_DIR!\build\native\bin\x64\D3D12Core.dll" "%BUILD_DIR%\D3D12\" >nul
    copy /y "!AGILITY_DIR!\build\native\bin\x64\d3d12SDKLayers.dll" "%BUILD_DIR%\D3D12\" >nul
    copy /y "!DXC_DIR!\build\native\bin\x64\dxcompiler.dll" "%BUILD_DIR%\" >nul
    copy /y "!DXC_DIR!\build\native\bin\x64\dxil.dll" "%BUILD_DIR%\" >nul
)

echo Built %BUILD_DIR%\zest-template.exe
endlocal
