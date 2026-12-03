@echo off
rem Export every art\src\*.aseprite to art\export (Windows).
rem If Aseprite is installed elsewhere, change only the next line.
set ASEPRITE="C:\Program Files\Aseprite\Aseprite.exe"
cd /d "%~dp0"
for %%f in (src\*.aseprite) do (
  %ASEPRITE% -b "%%f" --sheet-type horizontal --list-tags --format json-array --sheet "export\%%~nf.png" --data "export\%%~nf.json"
  echo exported: %%~nf
)
