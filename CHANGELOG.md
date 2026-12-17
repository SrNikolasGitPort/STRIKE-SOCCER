# Changelog

Formato baseado em [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/).

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:8816ce8b84c2675e3a6076d21060e69a349930203c18ba9e3043c93f84e06b51 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:0fe9b70c58b9f4427d3c7e64ac314ea019012a4bf1a386f187c02ab0a738c9c6 -->

## 1.0.0-rc4 — Arena Noturna

- Gramado e marcações no mesmo material, refletores segmentados e relevo de tecido por qualidade gráfica.
- Menu, placar, materiais dos personagens, bola e Despertar renovados.
- Efeitos de habilidade acompanham o contato e a trajetória. Impacto Kaiser e Chute do Colapso recebem novos valores de potência e recarga; desarme fora do alcance não dá bônus.

[Resumo do rework, balanceamento e downloads](docs/releases/v1.0.0-rc4.md)

## Melhorias em andamento

<!-- /coderabbit-ai-generated:v1 -->

- A prévia do chute curvo usa o mesmo sentido de curva aplicado à bola.
- Redes com fios visíveis e placas do estádio agrupadas em uma malha para reduzir chamadas de desenho.
- A publicação de uma release preserva as demais releases e tags.
- Menu principal e escolha de modo renovados, com destaque para o personagem selecionado.
- Chute Direto do Isagi ganha potência ao finalizar uma bola que chega ao jogador; a seleção explica a condição.
- Habilidades mostram avisos de recarga e Despertar, e seus tipos aparecem na seleção.
- Retratos e rostos procedurais renovados para os 31 personagens, com geração reproduzível.
- Drible Elástico do Bachira tem finta, corte e aceleração; Calcanhar Reverso do Isagi é mais forte com a bola atrás.
- Passes especiais aplicam o bônus ao parceiro escolhido; chutes atrasados preservam a habilidade de origem.
- Modelos usam formas arredondadas e preservam as cores das mangas; corrida e chute receberam ajustes de animação.
<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:86b5e64617be63128f360ae31378289b4e39d3fdcc822de9f22d518a42276d78 -->

- Chutes fortes têm traço direcional e o Drible Elástico recebeu som próprio; removido impacto sonoro duplicado de habilidades.
- RC3: a caneta exige controle da bola ao alcance, a finta respeita o lado escolhido, e desarmes de habilidade e ondas de choque respeitam escudo e imunidade. Reo só sorteia chutes que pode executar.


<!-- /coderabbit-ai-generated:v1 -->


<!-- /coderabbit-ai-generated:v1 -->

## Multiplayer online (relay)
- Menu simples: **Jogar** (criar sala pública/privada com nome padrão, entrar por código, lista de salas), **Amigos**, **Ranking** e **Conta**.
- Multiplayer pela internet sem abrir porta (sem LAN): código de sala automático de 6 letras, com botão Copiar.
- Login com usuário e senha (salvos na conta, progresso na nuvem) e e-mail com código de 6 dígitos para recuperar a conta.
- Amigos: buscar jogador por usuário/apelido, adicionar, ver quando está em sala pública e entrar.
- Ranking online (vitória 3 pts, empate 1).
- Ping na sala e na partida; salas travam quando a partida começa; mensagens de erro claras.
- Versões antigas do jogo não entram em salas desta versão.

## 1.0.0-beta (tag única)

### Ajustes pós-beta
- Contas: cadastro/login por usuário e senha (servidor próprio em `server/`), progresso salvo na nuvem (moedas, XP, personagens liberados, missões, carreira, perfil, visual); campo "Servidor" no menu Multiplayer. Google continua opcional.
- Personalização completa: cores do uniforme/calção/cabelo/aura, tom de pele, chuteiras e 8 estilos de cabelo; agora os outros jogadores VEEM o seu visual e o seu nome + título nas salas online.
- Salas públicas na internet: lista de salas no servidor com batida de coração (30 s); sala só aparece se for alcançável (UPnP) e o IP do código bate com o do host.
- Goleiro mais inteligente (e balanceado): simula a trajetória da bola (gravidade, arrasto, efeito), fecha o ângulo em arco e sai no 1x1, tem tempo de reação e erro de leitura (chute forte é mais difícil de ler), defesa/espalme sorteados 1x por chute.
- Chute normal nerfado (~24% menos potência, carga um pouco mais longa); skills e Despertar não mudam.
- Otimização: modelos dos jogadores fundidos em ~14 malhas (antes ~48), cache de leitura de configuração, sombra de 1 passe, atlas de sombra menor, qualidade automática por aparelho (aparelho fraco começa no Baixo com sombra blob), governador que baixa o nível se o FPS não se sustenta (e lembra), limite de 60 FPS no celular, tela de toque redesenhada só quando necessário, aquecimento de shaders atrás de uma tela preta no início (menos engasgos nos primeiros efeitos), 1 luz direcional no Baixo, solver de física e AA de rugosidade mais leves.
- Release: continua uma tag só (v1.0.0-beta).
- Shift Lock: a tecla Shift (além de Tab) trava a câmera/mira no PC; no mobile continua o botão MIRA.
- Ball Predict do chute voltou: pontos menores, que somem perto da bola e crescem com a distância (sem a faixa azul no peito).
- Nome do jogo agora é só "Strike Soccer" (WAWA removido do logo, telões, menus e nomes dos arquivos do release).
- Melhoria geral: FOV que abre com a velocidade, cabeça dos jogadores acompanha a bola.
- Melhoria geral: gramado com listras mais marcadas, torcida que pula no gol, confete colorido, sombra blob sob a bola (altura legível mesmo em qualidade baixa) e poeira de grama ao correr.
- Chute analógico: arraste o botão CHUTE (lado = direção até ±50°, cima = altura) com seta de mira; no PC, X/C e F/Z.
- Chutes e passes bem mais rápidos (menos arrasto, carga mais curta).
- Removida a prévia azul do chute (ficou só na Metavisão); cotovelo do avatar corrigido (braço não fica mais torto).
- QOL: tamanho/opacidade dos botões e sensibilidade da câmera nas Configurações, marcador do alvo do passe, pausa automática ao sair do app, toggles de tremor de câmera, seta da bola e resolução dinâmica; botões mobile sem sobreposição.
- Sprint removido: o jogador corre sozinho gastando stamina (barra fica vermelha no fim); botões mobile reorganizados em arco ao redor do CHUTE.
- Cabeceio: bola alta ao alcance da cabeça; segure Chute/Passe e o jogador pula e cabeceia.
- Avatares em estilo Roblox (blocos, cabelo em blocos, rosto anime).
- Meta-Visão: piso quadriculado animado no campo todo (ondas, ladrilhos piscando, ladrilho aceso sob cada jogador e a bola).
- Meta-Visão do Nikolas fundida com o Olhar de Predador; Kaiser Impact muito mais rápido (chute mais veloz do jogo).
- Estádio neon: anéis de LED, guirlandas coloridas, faixas "GOAL!!" e telões.
- VFX de impacto 2D+3D nos chutes fortes; física de rolagem da bola; resolução dinâmica para manter o FPS.
- Chute curvo lógico: curva sempre para o lado do campo do jogador (esquerda→esquerda, direita→direita), com limite de ângulo e menos efeito.
- Skills de defesa roubam a bola em área; as de Despertar tocam cutscene de roubo própria de cada personagem (7 estilos).
- Meta-Visão com +80% de duração e anéis no chão marcando aliados e adversários.
- Nikolas: passivas de Classe Admin (velocidade, força, recarga, Fluxo, resistência a stun) e nova descrição.
- Modelos 3D com joelhos, cotovelos, mãos, chuteiras, meiões, pescoço e orelhas; animação articulada; tremor/poeira nos chutes.
- Áudio mobile: sem vibração nos botões, mix 48 kHz e buffer maior (menos falhas de som).
- Cutscenes únicas por personagem (câmera, VFX, cores e som próprios) e sem textos de skill/Despertar.
- Saque justo: parede invisível para quem não saca, valendo para jogador e adversário.
- Bots mais fracos; chute curvo bem mais curvo; física da bola (arrasto, rolagem, rastro luminoso).
- Botões mobile redesenhados (cores, brilho, vibração, anel de Despertar); ambiente com bloom, névoa, SSAO e luz de contorno.
- Nikolas (Admin) com todos os status 100.
- Novo personagem: **Nikolas (Classe Admin)**, trancado por senha, com Ambidestria, 4 skills + 4 de Despertar e Meta-Visão 8D.
- Botão de drible: só pedalada (sem zigzag). Skills de drible seguem com variações.
- Câmera para cima = chute alto (chute normal, skills de chute e tiros múltiplos).
- Campo maior (80x46) com arquibancadas, placas, refletores e marcações novas.
- Metavisão/Dimensão Omnisférica cobre o campo todo.
- Ball Predict mostra onde a bola aérea vai cair.
- Goleiro preso à área, reflexo melhor; bots nerfados (reação, mira, ritmo, carrinho).
- Bola não escapa do pé durante skills de movimento.
- Skills de defesa (roubo, onda, bloqueio) melhoradas.
- Yukimiya (Imperador, Flow) nerfado; Kaiser Impact buffado.
- Controles: pulo, mira vertical (chutar para cima, F/Z ou arrastar o botão de chute), trava de mira (Tab), botão de bola alta removido.
- Ball Predict (trajetória do chute) e versão avançada na Metavisão.
- Passe direto no parceiro mirado; sem mira vai para um parceiro aberto (balanceado).
- Carrinho de desarme (rouba e derruba), drible com pedaladas e Angle Breaker, skills de drible (zigzag, elástico, roleta, finta, caneta).
- Goleiro bot por time.
- Metavisão: buff mínimo de velocidade, Ball Predict avançada e Dimensão Omnisférica própria de cada personagem (cúpula quadriculada 3D + motivos); hitbox/interceptação para Aiku e Karasu.
- Rin: Chute Curvo (bem mais curvo) e Chute Curvo Destrutivo (Nel).
- Sae (cabelo rosa, olhos verdes) e Shidou (cabelo amarelo com mechas rosas, olhos rosas) corrigidos.
- Perfil: apelido, bio, título, avatar, status da carreira, histórico e personalização de cores.
- Interface mobile com margens seguras, menus animados, músicas novas (menu, partida, despertar, vitória).
- Skills retrabalhadas e rebalanceadas.

## 1.0.0-rc2 (em andamento)

### Otimização mobile e preparação de release
- Reduzido o orçamento de partículas CPU por nível gráfico e limitado o número máximo por emissor para suavizar picos de habilidades simultâneas.
- Reduzida a quantidade de sprites e a frequência de reconstrução dos raios de VFX em qualidade Baixa/Média.
- Limitado o atlas de sombras a 1024 no mobile, com filtro de sombra econômico e distância menor.
- SSAO desativado no mobile para evitar custo elevado de pós-processamento; glow e neblina continuam dependentes da qualidade.
- Pool de efeitos de áudio ajustado para 16 vozes no mobile (24 no desktop).
- Workflow de Release corrigido para preservar tags e Releases anteriores; APK sem keystore é identificado como build de debug/teste.
- Versão de exportação atualizada para 1.0.0-rc2 (Android versionCode 2).
- Balanceamento: médias por raridade normalizadas (raro 64, épico 70, lendário 75, mítico 80, World Class 86, Nel 88, GOAT 82) e limites nos parâmetros de skill.
- TEMPORÁRIO: `dev.unlock_all` em gameplay.json libera todos os personagens, Nel e GOAT (e todas as skills de Despertar) para testes.
- Cutscene de despertar: câmera cinemática orbitando o jogador, pose, anéis, letterbox, câmera lenta local (só offline).
- Skills de Despertar do jogador têm cutscene cinemática própria.
- Parâmetro `immune` das skills de esquiva agora é respeitado.

## [1.0.0-rc1] - 2026-11-27

### Adicionado
- 30 personagens (20 base + 9 formas Nel World Class + Igaguri GOAT), 137 skills, 30 missões Nel, raridades
- Skills por dados com 15 tipos de efeito; Despertar com 2–3 skills; **barra de Fluxo = Despertar** (encha e aperte G)
- Cutscenes de skill (letterbox, FOV punch, onomatopeias em kana, câmera lenta local offline)
- Bots, modos 2v2, 4v4 e Treinamento; resultado com moedas/XP; progressão e save; loja por raridade
- Menus completos (principal, modos, seleção com cartas/ficha/missões, configurações PT/EN)
- Câmera orbital estilo Roblox (botão direito/setas/analógico/arrastar), movimento e mira relativos à câmera
- Drible (Q) e desarme (C/Espaço); HUD de skills em quadrados nomeados
- Multiplayer: host autoritativo (ENet), código de sala, UPnP, LAN, servidor mestre opcional, amigos, login Google (device flow)
- 122 texturas PNG e 43 sons/músicas gerados por scripts (`tools/`)
- Testes headless de sistemas no CI

### Limitações conhecidas
- Online e login Google não puderam ser testados com dispositivos reais por mim; teste e reporte
- Imagens oficiais do mangá não são incluídas (direitos autorais): use `assets/custom_portraits/`
- Hiori: raridade provisória (Épico) — aguardando confirmação

## [0.1.0-m1] - 2026-11-26

### Adicionado
- Projeto Godot 4.3 (renderer Mobile) em `game/`
- Campo 3D procedural com traves, rede, arena fechada e refletores
- Bola com física responsiva (quique, atrito, arrasto, efeito)
- Jogador controlável (Isagi placeholder): corrida, sprint com stamina, condução, chute com força, passe, passe alto e curva
- Câmera 3ª pessoa dinâmica com tremor de impacto
- HUD: placar, cronômetro, stamina, barra de força, mensagens e FPS
- Controles de teclado, gamepad e toque (joystick + botões virtuais)
- Partida de 5 minutos com gol em câmera lenta e fim de jogo
- Qualidade gráfica Baixo/Médio/Alto
- Config em JSON, tabela de raridades (azul, roxo, amarelo, vermelho, branco)
- CI: validação de dados, checagem de GDScript, export Windows/Android e Release por tag
- Documentação: README, DECISIONS, SETUP, ROADMAP, TESTING, SKILLS_RESEARCH
