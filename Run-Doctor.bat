@echo off
rem Double-click to run the read-only check. Click Yes on the prompt so every check can run.
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','\"%~dp0Doctor.ps1\"','-Json','\"%~dp0doctor-report.json\"'"
