# Servidor no seu PC (grátis, sem conta, sem cartão)

Serve para testar com amigos. O servidor só funciona enquanto o PC estiver ligado.

1. Instale o Python 3 (python.org, marque "Add Python to PATH").
2. Baixe este repositório (Code → Download ZIP) e abra `deploy/pc/iniciar-servidor.bat` (Windows) ou `iniciar-servidor.sh`.
3. Na janela do túnel aparece `https://algo.trycloudflare.com`. Esse é o endereço do servidor.
4. No jogo: Multiplayer → CONTA → Servidor → cole o endereço. Todos os jogadores colam o mesmo.
5. O endereço MUDA toda vez que você reinicia o túnel; mande o novo aos amigos.

Limites: sem e-mail (SMTP) a menos que você defina as variáveis `SMTP_*` antes de iniciar; o ping depende da sua internet de casa.
