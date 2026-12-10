#!/usr/bin/env bash
# Servidor no seu PC (Linux/macOS) + túnel grátis da Cloudflare (sem conta). Precisa de python3 e cloudflared.
set -e
cd "$(dirname "$0")/../../server"
command -v cloudflared >/dev/null || { echo "Instale o cloudflared: https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/"; exit 1; }
export PORT=8080 TRUST_PROXY=1 DATA_DIR="$(cd ..; pwd)/deploy/pc/dados"
mkdir -p "$DATA_DIR"
python3 strike_server.py &
trap 'kill $!' EXIT
sleep 2
echo "Procure o endereço https://....trycloudflare.com e cole no jogo: Multiplayer > CONTA > Servidor"
cloudflared tunnel --url http://localhost:8080
