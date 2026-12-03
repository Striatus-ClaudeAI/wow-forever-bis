@echo off
title WoW Forever BiS - checking for guide updates
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\fetch.ps1"
if errorlevel 1 (
  echo.
  echo Could not fetch data. Press a key to close.
  pause >nul
  exit /b 1
)
start "" "%~dp0app\index.html"
