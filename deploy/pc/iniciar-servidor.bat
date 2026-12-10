@echo off
chcp 65001 >nul
title Strike Soccer - Servidor no PC
REM Requer Python 3 instalado (python.org, marque "Add to PATH"). Gratis, sem conta e sem cartao.
cd /d "%~dp0\..\..\server"
where python >nul 2>nul || (echo Instale o Python 3 em python.org e rode de novo. & pause & exit /b 1)
if not exist cloudflared.exe (
  echo Baixando o tunel da Cloudflare...
  powershell -NoProfile -Command "Invoke-WebRequest https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-windows-amd64.exe -OutFile cloudflared.exe"
)
set PORT=8080
set DATA_DIR=%~dp0dados
set TRUST_PROXY=1
if not exist "%DATA_DIR%" mkdir "%DATA_DIR%"
start "Servidor do jogo" cmd /k python strike_server.py
timeout /t 2 >nul
echo.
echo ============================================================
echo  Procure abaixo o endereco:  https://alguma-coisa.trycloudflare.com
echo  Cole esse endereco no jogo: Multiplayer ^> CONTA ^> Servidor
echo  (cada pessoa que for jogar cola o MESMO endereco)
echo  Deixe esta janela e a do servidor abertas enquanto jogam.
echo ============================================================
cloudflared.exe tunnel --url http://localhost:8080
