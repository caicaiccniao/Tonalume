@echo off
setlocal EnableExtensions
set "ELECTRON_RUN_AS_NODE="
cd /d "%~dp0"
set "LOG=%~dp0startup.log"
> "%LOG%" echo ===== start %date% %time% =====

rem 找 node
set "NODE=node"
where node >nul 2>nul || if exist "C:\Program Files\nodejs\node.exe" set "NODE=C:\Program Files\nodejs\node.exe"

rem 第 1 次：常规（禁用沙箱）
"%NODE%" "%~dp0node_modules\electron\cli.js" . --no-sandbox --enable-logging >> "%LOG%" 2>&1
set "CODE=%errorlevel%"
>> "%LOG%" echo [run1] exit=%CODE%
if "%CODE%"=="0" goto done

rem 第 2 次：禁用 GPU + 软件渲染
>> "%LOG%" echo [run2] retry with --disable-gpu --disable-software-rasterizer
"%NODE%" "%~dp0node_modules\electron\cli.js" . --no-sandbox --disable-gpu --disable-software-rasterizer --use-angle=swiftshader >> "%LOG%" 2>&1
set "CODE=%errorlevel%"
>> "%LOG%" echo [run2] exit=%CODE%
if "%CODE%"=="0" goto done

rem 第 3 次：完全禁用硬件加速
>> "%LOG%" echo [run3] retry with --disable-gpu --in-process-gpu
"%NODE%" "%~dp0node_modules\electron\cli.js" . --no-sandbox --disable-gpu --in-process-gpu >> "%LOG%" 2>&1
>> "%LOG%" echo [run3] exit=%errorlevel%

:done
echo.
echo ===== 启动日志（尾部）=====
powershell -NoProfile -Command "Get-Content '%LOG%' -Tail 30"
echo.
echo 完整日志在: %LOG%
echo.
pause
endlocal
