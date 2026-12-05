@echo off
setlocal EnableDelayedExpansion

if /i "%~1"=="--mozc-only" set "MOZC_ONLY=1"

:: ==============================================
:: MyIME Build Script - x64
:: ==============================================
:: This script builds the x64 version:
:: 1. Check dependencies
:: 2. Build Swift DLL
:: 3. Copy llama.cpp dependencies
:: 4. Build Mozc with Bazel (includes MSI installer)
:: ==============================================

set "ROOT_DIR=%~dp0"
set "SWIFT_DIR=%ROOT_DIR%src\swift-engine"
set "MOZC_SRC=%ROOT_DIR%mozc\src"
set "BUILD_DIR=%ROOT_DIR%build"
set "OUTPUT_DIR=%BUILD_DIR%\x64\release"

:: リポジトリルート以外から起動された場合でも、相対パス前提の処理
:: (llama.cpp-src/llama.cpp-build の生成先など) が破綻しないようにする
pushd "%ROOT_DIR%"

echo ==============================================
echo MyIME Build Script - x64
echo ==============================================
echo.

:: ==============================================
:: Step 1: Check Dependencies
:: ==============================================
echo [Step 1/4] Checking dependencies...
echo.

set "DEPS_OK=1"

:: Check Swift
echo Checking Swift...
where swift >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo   [ERROR] Swift not found in PATH
    echo   Please install Swift 6.3.3 or later from:
    echo   https://www.swift.org/download/
    set "DEPS_OK=0"
) else (
    for /f "tokens=*" %%v in ('swift --version 2^>^&1 ^| findstr /R "Swift version"') do (
        echo   [OK] %%v
    )
)

:: Check Visual Studio
echo.
echo Checking Visual Studio...
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" (
    echo   [ERROR] vswhere.exe not found
    echo   Please install Visual Studio 2022 with C++ workload
    set "DEPS_OK=0"
) else (
    for /f "usebackq delims=" %%i in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2^>nul`) do (
        set "VS_PATH=%%i"
    )
    if defined VS_PATH (
        echo   [OK] Visual Studio found at: !VS_PATH!

        :: Find MSVC version directory
        set "MSVC_PATH="
        for /d %%v in ("!VS_PATH!\VC\Tools\MSVC\*") do (
            set "MSVC_PATH=%%v"
        )

        if defined MSVC_PATH (
            if exist "!MSVC_PATH!\bin\Hostx64\x64\cl.exe" (
                echo   [OK] x64 compiler found
            ) else (
                echo   [ERROR] x64 compiler not found
                set "DEPS_OK=0"
            )
        ) else (
            echo   [ERROR] MSVC tools not found
            set "DEPS_OK=0"
        )
    ) else (
        echo   [ERROR] Visual Studio 2022 with C++ workload not found
        set "DEPS_OK=0"
    )
)

:: Check Python
echo.
echo Checking Python...
where python >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo   [ERROR] Python not found in PATH
    set "DEPS_OK=0"
) else (
    for /f "tokens=*" %%v in ('python --version 2^>^&1') do (
        echo   [OK] %%v
    )
)

:: Check Bazelisk
echo.
echo Checking Bazelisk...
where bazelisk >nul 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo   [ERROR] Bazelisk not found in PATH
    set "DEPS_OK=0"
) else (
    echo   [OK] Bazelisk found
)

:: Check Windows SDK
echo.
echo Checking Windows SDK...
set "WIN_SDK_FOUND="
for %%v in (10.0.26220.0 10.0.22621.0 10.0.22000.0 10.0.19041.0 10.0.18362.0 10.0.17763.0) do (
    if exist "%ProgramFiles(x86)%\Windows Kits\10\Include\%%v\ucrt" (
        set "WIN_SDK_VERSION=%%v"
        set "WIN_SDK_FOUND=1"
        goto :sdk_check_done
    )
)
:sdk_check_done
if defined WIN_SDK_FOUND (
    echo   [OK] Windows SDK %WIN_SDK_VERSION%
) else (
    echo   [ERROR] Windows SDK not found
    set "DEPS_OK=0"
)

:: Check Swift Runtime DLLs
echo.
echo Checking Swift Runtime...
set "SWIFT_RUNTIME_FOUND="
for %%p in ("%LocalAppData%\Programs\Swift\Runtimes" "%ProgramFiles%\Swift\Runtimes" "%SystemDrive%\Library\Swift\Runtimes") do (
    if exist "%%~p" (
        for /d %%t in ("%%~p\*") do (
            if exist "%%t\usr\bin\swiftCore.dll" (
                set "SWIFT_RUNTIME_FOUND=%%t\usr\bin"
                goto :swift_runtime_check_done
            )
        )
    )
)
:swift_runtime_check_done
if defined SWIFT_RUNTIME_FOUND (
    echo   [OK] Swift Runtime found at: %SWIFT_RUNTIME_FOUND%
) else (
    echo   [ERROR] Swift Runtime DLLs not found
    set "DEPS_OK=0"
)

:: Check llama.cpp dependencies
echo.
echo Checking llama.cpp dependencies...
set "LLAMA_BUILD=%ROOT_DIR%src\AzooKeyKanaKanjiConverter\lib\windows"
for /f "usebackq tokens=1,* delims==" %%a in ("%ROOT_DIR%scripts\llama-cpp-version.env") do set "%%a=%%b"
set "LLAMA_MARKER=%LLAMA_BUILD%\.myime-llama-build"
set "LLAMA_EXPECTED_BUILD=%LLAMA_CPP_VERSION%-dl-vulkan"
set "LLAMA_ACTUAL_BUILD="
set "LLAMA_REBUILD=1"
if exist "%LLAMA_MARKER%" set /p LLAMA_ACTUAL_BUILD=<"%LLAMA_MARKER%"
if exist "%LLAMA_BUILD%\llama.lib" if "%LLAMA_ACTUAL_BUILD%"=="%LLAMA_EXPECTED_BUILD%" set "LLAMA_REBUILD=0"
if "%LLAMA_REBUILD%"=="0" (
    echo   [OK] llama.cpp x64 libs found
) else (
    echo   llama.cpp libs not found or stale. Building from source...
    :: バージョンは scripts\llama-cpp-version.env で一元管理（第2引数を空にすると同ファイルの値を使用）
    call "%ROOT_DIR%scripts\ci\build-llama-cpp.bat" x64 "" llama.cpp-build
    if !ERRORLEVEL! NEQ 0 (
        echo   [ERROR] llama.cpp build failed
        set "DEPS_OK=0"
    ) else (
        powershell -ExecutionPolicy Bypass -File "%ROOT_DIR%scripts\ci\copy-llama-dlls.ps1" -Arch x64 -SourceDir llama.cpp-build
        if !ERRORLEVEL! NEQ 0 (
            echo   [ERROR] Failed to copy llama.cpp libs
            set "DEPS_OK=0"
        ) else (
            echo   [OK] llama.cpp x64 libs built and installed
        )
    )
)

:: Summary
echo.
if "%DEPS_OK%"=="0" (
    echo ==============================================
    echo [ERROR] Missing dependencies. Please install them and try again.
    echo ==============================================
    goto :fail
)

echo All dependencies found!
echo.

:: ==============================================
:: Step 2: Build Swift DLL
:: ==============================================
echo [Step 2/4] Building Swift DLL...
echo.

:: Create output directory
if not exist "%OUTPUT_DIR%" mkdir "%OUTPUT_DIR%"

:: Setup Visual Studio environment
echo Setting up Visual Studio environment...
call "%VS_PATH%\VC\Auxiliary\Build\vcvarsall.bat" x64 >nul 2>&1

:: Change to Swift directory
if defined MOZC_ONLY goto :use_existing_swift_dll

pushd "%SWIFT_DIR%"

:: Build Swift package (Zenzai is enabled via Package.swift dependency)
echo Building Swift package with Zenzai support (this may take a few minutes)...
swift build -c release --arch x86_64
if %ERRORLEVEL% NEQ 0 (
    echo [ERROR] Swift build failed
    goto :fail_pop2
)

:: Copy DLL to output directory
set "SWIFT_DLL=%SWIFT_DIR%\.build\release\azookey-engine.dll"
if not exist "%SWIFT_DLL%" (
    echo [ERROR] azookey-engine.dll not found in build output
    goto :fail_pop2
)

copy /y "%SWIFT_DLL%" "%OUTPUT_DIR%\azookey-engine.dll" >nul
echo Copied: azookey-engine.dll

:: Copy Swift runtime libraries
:: DLLリストと探索ロジックは scripts\ci\copy-swift-runtime.ps1 に一元化
:: (フォールバック探索: インストーラ形式 / swift.exe隣接 / SDKROOT由来)
powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT_DIR%scripts\ci\copy-swift-runtime.ps1" -OutputDir "%OUTPUT_DIR%"
if !ERRORLEVEL! NEQ 0 (
    echo [ERROR] Swift runtime DLLs missing - see messages above
    goto :fail_pop2
)

:: Copy Swift resource bundles (dictionary data)
echo Copying Swift resource bundles...
set "SWIFT_BUILD_DIR=%SWIFT_DIR%\.build\release"
for %%d in (
    AzooKeyKanaKanjiConverter_KanaKanjiConverterModuleWithDefaultDictionary.resources
    AzooKeyKanaKanjiConverter_EfficientNGram.resources
) do (
    if exist "%SWIFT_BUILD_DIR%\%%d" (
        robocopy "%SWIFT_BUILD_DIR%\%%d" "%OUTPUT_DIR%\%%d" /E /NFL /NDL /NJH /NJS /NC /NS /NP >nul
        echo   Copied: %%d
    )
)

popd

echo Swift x64 DLL build completed.
echo.
goto :swift_dll_ready

:use_existing_swift_dll
echo Skipping Swift DLL build (--mozc-only).
if not exist "%OUTPUT_DIR%\azookey-engine.dll" (
    echo [ERROR] Prebuilt azookey-engine.dll not found: %OUTPUT_DIR%\azookey-engine.dll
    echo Run build-x64.bat without --mozc-only first.
    goto :fail
)
echo Using existing: %OUTPUT_DIR%\azookey-engine.dll
echo.

:swift_dll_ready

:: ==============================================
:: Step 3: Copy llama.cpp dependencies
:: ==============================================
echo [Step 3/4] Copying llama.cpp dependencies...
echo.

set "LLAMA_BUILD=%ROOT_DIR%src\AzooKeyKanaKanjiConverter\lib\windows"
:: DLL 一覧は scripts\ci\copy-llama-dlls.ps1 に一元化（括弧ブロック内の :: は cmd の構文を壊すため外に置く）
if exist "%LLAMA_BUILD%" (
    echo Copying x64 llama.cpp DLLs...
    for /f "usebackq delims=" %%f in (`powershell -NoProfile -ExecutionPolicy Bypass -File "%ROOT_DIR%scripts\ci\copy-llama-dlls.ps1" -ListOnly`) do (
        if exist "%LLAMA_BUILD%\%%f" (
            copy /y "%LLAMA_BUILD%\%%f" "%OUTPUT_DIR%\" >nul
            echo   Copied: %%f
        )
    )
) else (
    echo [WARNING] llama.cpp x64 build directory not found
)

echo.

:: ==============================================
:: Step 4: Build Mozc with Bazel
:: ==============================================
echo [Step 4/4] Building Mozc with Bazel...
echo.

pushd "%MOZC_SRC%"

:: Check Clang version (requires 19.0.0 or newer for MSVC 14.44+ STL headers)
"C:\Program Files\LLVM\bin\clang-cl.exe" --version > "%TEMP%\clang_ver.txt" 2>&1
if !ERRORLEVEL! NEQ 0 (
    echo [ERROR] clang-cl.exe が見つかりません。LLVM をインストールしてください。
    echo   winget install LLVM.LLVM
    goto :fail_pop2
)
for /f "tokens=3" %%v in ('findstr /c:"clang version" "%TEMP%\clang_ver.txt"') do set CLANG_VER=%%v
for /f "tokens=1 delims=." %%m in ("!CLANG_VER!") do set CLANG_MAJOR=%%m
if !CLANG_MAJOR! LSS 19 (
    echo [ERROR] Clang のバージョンが古いです: !CLANG_VER!
    echo   MSVC 14.44 の STL ヘッダは Clang 19.0.0 以上が必要です。
    echo   以下のコマンドで LLVM をアップデートしてください:
    echo     winget upgrade LLVM.LLVM
    goto :fail_pop2
)
echo Clang version: %CLANG_VER% ... OK

:: Check and build Qt if needed
if not exist "third_party\qt\bin\Qt6Core.dll" (
    echo Qt not found, downloading Qt source...
    python build_tools\update_deps.py --nollvm --nomsys2 --nondk
    if !ERRORLEVEL! NEQ 0 (
        echo [ERROR] Qt source download failed
        goto :fail_pop2
    )
    echo Building Qt...
    python build_tools\build_qt.py --release --confirm_license
    if !ERRORLEVEL! NEQ 0 (
        echo [ERROR] Qt build failed
        goto :fail_pop2
    )
)

:: Run update_deps.py if needed
echo Checking dependencies...
python build_tools\update_deps.py --noqt --nollvm --nomsys2 --nondk

:: Build MSI installer with Bazel
echo.
echo Building x64 MSI installer with Bazel (this may take several minutes)...
echo   Output is being logged to: %ROOT_DIR%build-mozc.log
:: NOTE: 以前あった UACインストーラ検出回避 (__COMPAT_LAYER=RunAsInvoker) は、
:: upstream がビルドツールを build_msi に改名して解決済みのため削除 (mozc#1519)
for /f "usebackq delims=" %%V in (`powershell -NoProfile -ExecutionPolicy Bypass -Command "$epoch=[datetime]'2009-05-24T00:00:00Z'; $now=(Get-Date).ToUniversalTime(); $days=[int](($now.Date - $epoch).TotalDays); $revision=[int]$now.ToString('HHmm'); $v=Get-Content 'version.bzl'; $major=($v -match '^MAJOR = ')[0] -replace '^MAJOR = ',''; $minor=($v -match '^MINOR = ')[0] -replace '^MINOR = ',''; '{0}.{1}.{2}.{3}' -f $major,$minor,$days,$revision"`) do set "MOZC_AUTO_VERSION=%%V"
echo   Mozc version override: %MOZC_AUTO_VERSION%
bazelisk build --config=oss_windows --spawn_strategy=local --action_env=MOZC_VERSION=%MOZC_AUTO_VERSION% //win32/installer:installer_x64 > "%ROOT_DIR%build-mozc.log" 2>&1
if %ERRORLEVEL% NEQ 0 (
    echo [ERROR] Bazel x64 build failed
    echo   See build-mozc.log for details
    goto :fail_pop2
)
echo   Bazel build completed successfully

:: Copy MSI to root
set "MSI_PATH=%MOZC_SRC%\bazel-bin\win32\installer\Mozc_x64.msi"
if exist "%MSI_PATH%" (
    if exist "%ROOT_DIR%Mozc_x64.msi" attrib -r "%ROOT_DIR%Mozc_x64.msi"
    copy /y "%MSI_PATH%" "%ROOT_DIR%Mozc_x64.msi" >nul
    if !ERRORLEVEL! NEQ 0 (
        echo [ERROR] Failed to copy MSI to root: %ROOT_DIR%Mozc_x64.msi
        goto :fail_pop2
    )
    attrib -r "%ROOT_DIR%Mozc_x64.msi"
    echo.
    echo x64 MSI installer created: %ROOT_DIR%Mozc_x64.msi
) else (
    echo [ERROR] MSI not found at expected path: %MSI_PATH%
    goto :fail_pop2
)

popd

echo.
echo ==============================================
echo Build completed successfully!
echo ==============================================
echo.
echo Output files:
echo   DLL: %OUTPUT_DIR%\azookey-engine.dll
echo   MSI: %ROOT_DIR%Mozc_x64.msi
echo.
echo To install the IME:
echo   1. Uninstall any existing Mozc/MyIME
echo   2. Run Mozc_x64.msi as administrator
echo   3. Restart your computer
echo.

popd
endlocal
exit /b 0

:: 失敗時はディレクトリスタックを巻き戻して呼び出し元の cwd を保つ
:fail_pop2
popd
:fail
popd
exit /b 1
