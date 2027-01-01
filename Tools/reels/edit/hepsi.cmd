@echo off
rem Tum kareleri ekran kartinda cikarir. Kareler: %USERPROFILE%\otobus-kare\KAMERA
set B="C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"
set K=%USERPROFILE%\otobus-kare
set S=%~dp0sehir.py
if not exist "%K%" mkdir "%K%"
del "%K%\bitti.txt" 2>nul
for %%C in (iz:0-73:260 arka:0-59:260 yan:0-58:420 teker:0-54:330 on:0-32:500 ust:0-53:260) do for /f "tokens=1-3 delims=:" %%a in ("%%C") do %B% -b --factory-startup -P "%S%" -- %%a %%b 1080 1920 64 "%K%\%%a" %%c > "%K%\%%a.log" 2>&1
echo BITTI > "%K%\bitti.txt"
