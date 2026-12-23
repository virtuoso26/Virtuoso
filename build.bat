@echo off
rem Сборка Виртуоза штатным компилятором Windows (csc.exe из .NET Framework 4.x).
rem Ничего устанавливать не нужно. Результат: папка dist\ с Virtuoso.exe и lessons\.
setlocal
cd /d "%~dp0"

set CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe
if not exist "%CSC%" (
    echo Не найден csc.exe: %CSC%
    echo Нужен .NET Framework 4.x ^(он входит в Windows 10 и 11^).
    exit /b 1
)

if not exist dist mkdir dist
"%CSC%" /nologo /target:winexe /optimize+ /codepage:65001 /out:dist\Virtuoso.exe ^
    /win32icon:src\logo.ico /resource:src\logo.ico,logo.ico ^
    /reference:System.dll /reference:System.Core.dll /reference:System.Drawing.dll /reference:System.Windows.Forms.dll ^
    src\Virtuoso.cs
if errorlevel 1 (
    echo Сборка не удалась.
    exit /b 1
)

xcopy /e /i /y /q lessons dist\lessons >nul
echo Готово: dist\Virtuoso.exe
