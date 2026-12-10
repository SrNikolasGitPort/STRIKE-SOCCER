# Servidor no celular Android (Termux) — grátis

1. Instale o **Termux pelo F-Droid** (f-droid.org/packages/com.termux). A versão da Play Store é antiga e não funciona direito.
2. Abra o Termux e rode:
   ```
   pkg install -y git
   git clone https://github.com/SrNikolasGitPort/STRIKE-SOCCER
   bash STRIKE-SOCCER/deploy/termux/iniciar.sh
   ```
3. Aparece um endereço `https://algo.trycloudflare.com`. No jogo: Multiplayer → CONTA → Servidor → cole. Os amigos colam o mesmo.
4. Configurações do Android: tire o Termux da economia de bateria ("sem restrições") e deixe-o aberto, senão o Android o mata.

O endereço muda toda vez que você reinicia. O celular precisa ficar ligado, com internet.

## Endereço automático no jogo
O jogo lê o endereço atual do servidor do arquivo `server.json` na raiz do repositório (no GitHub). Quando o túnel mudar de endereço, edite esse arquivo (GitHub → server.json → lápis → troque a "url" → Commit) e o jogo passa a usar o novo endereço em poucos minutos, sem nova versão. O que o jogador digitar em CONTA → Servidor tem prioridade sobre isso.
