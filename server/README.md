# Servidor Strike Soccer (contas + progresso + salas públicas)

Só Python 3 (sem dependências). Guarda contas (senha com PBKDF2-SHA256 + sal), progresso na nuvem
e a lista de salas públicas.

```bash
python3 server/strike_server.py          # http://localhost:8080  (PORT / DATA_DIR opcionais)
python3 server/test_server.py            # testes
```

## Publicar (precisa de HTTPS e de DISCO PERSISTENTE)
Sem disco persistente as contas somem a cada reinício. Opções: **Fly.io** (`server/fly.toml` +
`Dockerfile`, volume de 1 GB), Railway/Render com volume/disco, ou uma VPS qualquer com Caddy.

## Ligar o jogo ao servidor
- No app: Multiplayer → Conta → campo **Servidor** (cole a URL https).
- Ou no build: Secret `MASTER_SERVER_URL` do GitHub (o build escreve `online.json`).

## Limites conhecidos
- O servidor NÃO retransmite partidas: a partida é host-cliente (ENet/UDP). O host precisa de porta
  aberta (UPnP automático ou encaminhamento manual da UDP 24565). Celular em dados móveis (CGNAT)
  normalmente não consegue hospedar; jogar como convidado de um PC/rede aberta funciona.
- Progresso é "o último que salvou vence" (sem merge entre dois aparelhos ao mesmo tempo).

## Variáveis
- `PORT` (8080), `DATA_DIR` (./data).
- `TRUST_PROXY=1`: use quando houver proxy na frente (Fly/Render/Caddy) para o servidor enxergar o IP real
  do cliente. É necessário: salas públicas só são aceitas se o IP embutido no código for o de quem registra.
- Limites: 8 tentativas de login/cadastro por IP a cada 5 min, 3 salas por IP, 5 sessões por conta.


## Multiplayer por relay (internet)

O mesmo servidor também é o relay das partidas (`/ws`, WebSocket). Ninguém precisa abrir porta:
o host cria a sala, o servidor gera um código de 6 letras e os amigos entram com ele.

- `GET /rooms` lista salas públicas (salas privadas só entram por código; salas com partida iniciada ficam travadas).
- Limites: 300 salas, 3 por IP, 12 conexões por IP, 400 msgs/s por conexão, 40 s de inatividade.
- Atrás de proxy (Fly.io etc.) use `TRUST_PROXY=1`. Precisa de HTTPS/WSS para a internet.
- Sem servidor configurado o jogo cai para LAN (ENet + descoberta UDP).


## E-mail (códigos), ranking e amigos

- **E-mail com código:** a conta pode verificar um e-mail (código de 6 dígitos, vale 10 min, 5 tentativas). Serve para recuperar a senha. O servidor guarda só um HMAC do e-mail, nunca o endereço.
- **SMTP obrigatório para isso funcionar** (senão responde `mail_off`): `SMTP_HOST`, `SMTP_PORT` (587/465), `SMTP_USER`, `SMTP_PASS`, `SMTP_FROM`. Com Gmail use uma *senha de app*.
- **Conta Admin:** é decidida pelo servidor quando a conta verifica o e-mail certo (só um hash PBKDF2 salgado está no código; `STRIKE_ADMIN_HASH` troca). O jogo recebe só `admin: true/false`.
- `GET /lb` ranking (vitória 3 pts, empate 1). Só conta partida online com contas logadas nos dois times, de IPs diferentes (`LB_MIN_IPS`), com pelo menos `LB_MIN_SECS` s (60), uma vez por partida.
- `GET /search?q=` busca jogadores por usuário/apelido (para adicionar amigos).
- Limite honesto: o host informa o placar; o servidor valida e limita, mas dois amigos combinando (ou o mesmo dono com duas contas em IPs diferentes) ainda podem inflar o ranking.
