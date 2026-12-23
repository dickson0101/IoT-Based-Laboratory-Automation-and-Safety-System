@echo off
rem Tests the board's safety and automation rules on this computer.
rem Needs Visual Studio with C++; does not touch the ESP32.
setlocal
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
for /f "usebackq delims=" %%i in (`"%VSWHERE%" -latest -products * -property installationPath`) do set "VS=%%i"
if not defined VS (
  echo Visual Studio with C++ was not found.
  exit /b 1
)
call "%VS%\VC\Auxiliary\Build\vcvars64.bat" >nul 2>nul
set "OUT=%TEMP%\lab_core_test"
if not exist "%OUT%" mkdir "%OUT%"
cl /nologo /EHsc /W3 /O2 /std:c++14 /D_CRT_SECURE_NO_WARNINGS "%~dp0lab_core_test.cpp" /Fo"%OUT%\\" /Fe"%OUT%\lab_core_test.exe" || exit /b 1
"%OUT%\lab_core_test.exe" || exit /b 1
cl /nologo /EHsc /W3 /O2 /std:c++14 /D_CRT_SECURE_NO_WARNINGS /I"%~dp0stubs" /I"%~dp0..\..\lib\lab_core\src" "%~dp0controller_test.cpp" /Fo"%OUT%\\" /Fe"%OUT%\controller_test.exe" || exit /b 1
"%OUT%\controller_test.exe" || exit /b 1
set "JSON=%~dp0..\..\.pio\libdeps\freenove_esp32_s3_wroom\ArduinoJson\src"
cl /nologo /EHsc /W3 /O2 /std:c++14 /D_CRT_SECURE_NO_WARNINGS /I"%~dp0cloud_stubs" /I"%~dp0stubs" /I"%~dp0..\..\lib\lab_core\src" /I"%JSON%" "%~dp0cloud_test.cpp" /Fo"%OUT%\\" /Fe"%OUT%\cloud_test.exe" || exit /b 1
"%OUT%\cloud_test.exe"
exit /b %ERRORLEVEL%
