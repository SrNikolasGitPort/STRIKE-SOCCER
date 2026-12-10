#!/data/data/com.termux/files/usr/bin/bash
# Servidor do Strike Soccer rodando NO CELULAR (Termux) + túnel grátis da Cloudflare. Sem conta e sem cartão.
set -e
pkg update -y
pkg install -y python git cloudflared termux-api 2>/dev/null || pkg install -y python git cloudflared
termux-wake-lock 2>/dev/null || true      # impede o Android de dormir o Termux
cd "$(dirname "$0")/../../server"
export PORT=8080 TRUST_PROXY=1 DATA_DIR="$HOME/strike_dados"
mkdir -p "$DATA_DIR"
python strike_server.py &
trap 'kill $!' EXIT
sleep 2
echo
echo "================================================================"
echo " Procure abaixo:  https://alguma-coisa.trycloudflare.com"
echo " Cole no jogo: Multiplayer > CONTA > Servidor"
echo " Deixe o Termux aberto (notificação fixa) enquanto jogam."
echo "================================================================"
cloudflared tunnel --url http://localhost:8080
