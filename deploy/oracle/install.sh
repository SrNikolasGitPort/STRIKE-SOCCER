#!/usr/bin/env bash
# Instala o servidor do Strike Soccer numa VM Ubuntu da Oracle Cloud (Always Free).
# Uso:  DOMAIN=meujogo.duckdns.org bash install.sh
# (opcional, e-mail) SMTP_HOST=smtp.gmail.com SMTP_USER=voce@gmail.com SMTP_PASS=senha-de-app SMTP_FROM=voce@gmail.com
set -euo pipefail
: "${DOMAIN:?Defina DOMAIN, ex.: DOMAIN=meujogo.duckdns.org bash install.sh}"
cd "$(dirname "$0")"

if ! command -v docker >/dev/null; then
  curl -fsSL https://get.docker.com | sudo sh
  sudo usermod -aG docker "$USER" || true
fi

# A imagem Ubuntu da Oracle bloqueia 80/443 no firewall da própria VM.
sudo iptables -I INPUT -p tcp --dport 80 -j ACCEPT
sudo iptables -I INPUT -p tcp --dport 443 -j ACCEPT
command -v netfilter-persistent >/dev/null && sudo netfilter-persistent save || true

umask 077
cat > .env <<ENV
DOMAIN=$DOMAIN
SMTP_HOST=${SMTP_HOST:-}
SMTP_PORT=${SMTP_PORT:-587}
SMTP_USER=${SMTP_USER:-}
SMTP_PASS=${SMTP_PASS:-}
SMTP_FROM=${SMTP_FROM:-${SMTP_USER:-}}
ENV

sudo docker compose up -d --build
echo
echo "Pronto. Teste: curl https://$DOMAIN/health"
echo "URL para o jogo (secret MASTER_SERVER_URL): https://$DOMAIN"
