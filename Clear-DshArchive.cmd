@echo off
rem Clear archived sessions from DeepSeek Harness.
rem Usage in PowerShell (note the .\ prefix!):
rem   .\Clear-DshArchive.cmd -WhatIf   (preview only, safe while DSH is open)
rem   .\Clear-DshArchive.cmd           (clear; close DSH first)
rem   .\Clear-DshArchive.cmd -Force   (clear even while DSH is open)
rem Double-clicking this file also runs it.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Clear-DshArchive.ps1" %*
if errorlevel 1 echo.
rem Pause only when launched with no arguments (e.g. double-click), so a
rem shell invocation does not hang waiting for a key.
if "%~1"=="" pause
