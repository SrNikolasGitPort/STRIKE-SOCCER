# Otimização mobile — Strike Soccer

Esta etapa prioriza estabilidade térmica, custo de GPU/CPU e picos de memória em Android sem remover sistemas de jogo.

## Alterações aplicadas

- **Resolução dinâmica:** mantém o governador existente, com aquecimento inicial, amostras de FPS e redução gradual da escala 3D quando necessário.
- **Partículas CPU:** orçamento por emissor passa a respeitar o nível gráfico, com limites para evitar explosões de custo quando habilidades coincidem.
- **VFX de assinatura:** reduz a quantidade de sprites por motivo e reconstrói raios com menor frequência em Baixo/Médio.
- **Sombras:** o atlas no mobile fica limitado a 1024 mesmo no preset Alto; filtro e distância também são reduzidos.
- **Pós-processamento:** SSAO fica desativado no mobile; glow e neblina continuam vinculados ao nível gráfico.
- **Áudio:** pool de efeitos usa 16 vozes no mobile e 24 no desktop.

## Matriz gráfica esperada

| Opção | Baixo | Médio | Alto |
|---|---|---|---|
| Escala 3D base | 0.67 | 0.85 | 1.00 |
| Sombras no mobile | blob | atlas até 1024 | atlas até 1024 |
| SSAO no mobile | desligado | desligado | desligado |
| Partículas CPU | reduzidas | moderadas | completas, com teto por emissor |
| VFX de assinatura | reduzidos | moderados | completos |

A resolução dinâmica ainda pode reduzir temporariamente a escala 3D até 0.55 quando o FPS cai. O preset escolhido manualmente continua respeitado pelo governador.

## Como validar em aparelhos reais

CI comprova importação, parsing, exportação e testes headless, mas não mede temperatura, consumo de bateria ou FPS sustentado de um aparelho Android real. Antes de chamar esta build de otimizada para todos os celulares:

1. Teste pelo menos um aparelho de entrada, um intermediário e um topo de linha.
2. Faça uma partida 4v4 por 10 minutos, incluindo várias habilidades, Despertar, cutscenes e gols.
3. Registre FPS médio e quedas, temperatura, memória usada, tempo de carregamento e consumo de bateria.
4. Repita com Baixo/Médio/Alto e resolução dinâmica ligada/desligada.
5. Confirme áudio sem cortes, controles touch, suspensão/retorno do app e estabilidade após várias partidas.

## Release e assinatura Android

O workflow agora preserva versões e tags anteriores. A publicação continua acionada por uma tag v* ou por workflow_dispatch.

- O Windows é exportado como ZIP.
- Sem ANDROID_KEYSTORE_BASE64, ANDROID_KEYSTORE_USER e ANDROID_KEYSTORE_PASSWORD, a exportação Android de produção é ignorada e somente o APK debug/teste fica disponível.
- Configure os três secrets da keystore no GitHub antes de distribuir um APK Android de produção. Nunca envie a keystore ou senhas ao repositório.
- A versão de exportação foi atualizada para 1.0.0-rc2 / Android versionCode 2.

## Limites

Não há promessa de FPS universal: isso depende do chipset, driver, resolução e temperatura do aparelho. Os limites foram escolhidos para reduzir picos sem apagar efeitos centrais. Os testes físicos em aparelhos devem preceder a promoção de uma Release estável.
