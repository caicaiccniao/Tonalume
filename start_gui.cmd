@echo off
cd /d "%~dp0"
if exist "C:\Users\ASUS\miniconda3\pythonw.exe" (
  start "" "C:\Users\ASUS\miniconda3\pythonw.exe" "%~dp0app.py"
) else (
  start "" pythonw "%~dp0app.py"
)
