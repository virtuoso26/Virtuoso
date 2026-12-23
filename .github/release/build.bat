@echo off
rem Сборка Виртуоза из исходников штатным компилятором Windows (.NET Framework 4.x).
rem Результат: Virtuoso.exe в папке выше (рядом с папкой lessons).
setlocal
cd /d "%~dp0"

set CSC=%WINDIR%\Microsoft.NET\Framework\v4.0.30319\csc.exe
if not exist "%CSC%" (
    echo Не найден csc.exe: %CSC%
    exit /b 1
)

"%CSC%" /nologo /target:winexe /optimize+ /codepage:65001 /out:..\Virtuoso.exe ^
    /win32icon:logo.ico /resource:logo.ico,logo.ico ^
    /reference:System.dll /reference:System.Core.dll /reference:System.Drawing.dll /reference:System.Windows.Forms.dll ^
    Virtuoso.cs
if errorlevel 1 (
    echo Сборка не удалась.
    exit /b 1
)
echo Готово: ..\Virtuoso.exe
