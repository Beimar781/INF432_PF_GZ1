# Sube el estado actual del repo a GitHub con TU cuenta de git.
# Uso: clic derecho > "Ejecutar con PowerShell"  (o: powershell -ExecutionPolicy Bypass -File .\subir_inicial.ps1)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
if (-not (git config user.name))  { git config user.name  (Read-Host "Tu nombre para los commits") }
if (-not (git config user.email)) { git config user.email (Read-Host "Tu correo de GitHub") }
if (-not (Test-Path .git)) { git init -b main }
git add .
git commit -m "Estructura inicial, datos anonimizados y capa Bronce" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>" -m "Claude-Session: https://claude.ai/code/session_01EyV5cnmZdSPjrAFY2vsVgi"
if (-not (git remote)) { git remote add origin https://github.com/Beimar781/INF432_PF_GZ1.git }
git push -u origin main
Write-Host "Listo. Revisa https://github.com/Beimar781/INF432_PF_GZ1" -ForegroundColor Green
