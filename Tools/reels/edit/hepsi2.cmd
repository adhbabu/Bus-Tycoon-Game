@echo off
rem Tum kareleri ekran kartinda cikarir. Kareler: %USERPROFILE%\otobus-kare\KAMERA
set B="C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"
set K=%USERPROFILE%\otobus-kare
set S=%~dp0sehir.py
if not exist "%K%" mkdir "%K%"
del "%K%\bitti.txt" 2>nul
for %%C in (ust:53-0:260 on:32-0:500 teker:54-0:330 yan:58-0:420 arka:59-0:260 iz:73-0:260) do for /f "tokens=1-3 delims=:" %%a in ("%%C") do %B% -b --factory-startup -P "%S%" -- %%a %%b 1080 1920 32 "%K%\%%a" %%c > "%K%\%%a_2.log" 2>&1
echo BITTI > "%K%\bitti2.txt"
