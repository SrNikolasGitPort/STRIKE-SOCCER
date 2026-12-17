# Pipeline de modelos 3D com Tripo

Este projeto mantém a lógica de futebol, colisões, rede, câmera, equipes e habilidades no Player. O modelo GLB é somente a camada visual. Assim, um personagem Tripo pode ser adicionado sem substituir a lógica de gameplay.

## Estado atual

- O fluxo opcional de GLB está em game/scripts/gameplay/player.gd.
- O caminho automático é game/assets/models/players/<id>.glb.
- Se o arquivo não existir, não importar ou não tiver uma raiz Node3D, o jogo usa o modelo procedural atual.
- O GLB pode conter um AnimationPlayer. O jogo procura esse nó na hierarquia e tenta tocar animações pelo estado (idle, run, sprint, kick, charge, jump e slide).
- Ainda não há modelos Tripo incluídos neste commit. O visual só muda depois que os arquivos GLB forem gerados, revisados e adicionados ao projeto.

## Gerar no Tripo

1. Crie um personagem por vez, em corpo inteiro, com fundo simples e silhueta desobstruída.
2. Para um jogo móvel, comece pelo modelo da série P (topologia mais leve para jogos) ou use a série H para obter mais detalhe e reduza a malha antes da importação. A documentação Tripo descreve a série P como focada em baixa contagem de faces/topologia para tempo real, e a série H como geometria de alta precisão com materiais PBR.
3. Peça uma pose A neutra, anatomia consistente, mãos visíveis, pés paralelos e braços afastados do tronco. Evite pose de corrida/chute no modelo-base: essas ações devem vir de animações.
4. Gere/prepare texturas PBR e verifique que a roupa, pele, cabelo e chuteiras estão em materiais separados quando possível.
5. Faça rigging humanoide. O modelo estático sozinho não cria corrida, chute ou carrinho. Inclua um AnimationPlayer com clipes compatíveis, ou retargete animações próprias/licenciadas ao esqueleto exportado.
6. Baixe o resultado em GLB e guarde uma cópia local de segurança. Os links de download da API Tripo são temporários e os arquivos têm retenção limitada na plataforma; não dependa do link como armazenamento permanente.

Documentação oficial:
- https://developers.tripo3d.ai/en/docs/quick-start
- https://developers.tripo3d.ai/en/docs/generation-text-to-model/standard
- https://developers.tripo3d.ai/en/docs/generation-image-to-model/standard
- https://docs.godotengine.org/en/4.3/tutorials/assets_pipeline/importing_3d_scenes/available_formats.html

## Prompt base para o Tripo

Use como ponto de partida e personalize cabelo, rosto, cores e uniforme de cada atleta:

> Full-body original male football striker character for a premium 3D anime-sports game, semi-realistic anime realism, believable athletic human anatomy and natural body proportions, expressive but anatomically consistent face, detailed sculpted hair strands, high-quality skin shading, premium technical football jersey with realistic fabric weave, stitched seams and subtle folds, matching shorts, long football socks and modern football boots, original navy and electric-blue geometric uniform with no real-world logos, neutral symmetrical A-pose, arms slightly away from torso, open hands, feet flat and parallel, clean isolated studio presentation, game-ready clean topology, UV-unwrapped PBR materials, one character only.

Negative prompt:

> extra limbs, extra fingers, fused fingers, missing fingers, duplicate body parts, twisted joints, asymmetrical anatomy, cropped feet, cropped head, overlapping clothing, floating accessories, text, watermark, logo, base, pedestal, background objects.

## Requisitos de importação

Para cada personagem, salve o arquivo usando o ID do JSON:

- game/assets/models/players/isagi.glb
- game/assets/models/players/isagi_nel.glb
- game/assets/models/players/kaiser.glb

A Godot 4.3 importa GLB/glTF 2.0 diretamente. O modelo deve seguir estas convenções:

- A raiz importada deve ser Node3D.
- O ponto de origem deve ficar no centro entre os pés, no nível do chão.
- O personagem deve olhar para -Z por padrão. Se estiver virado para o lado errado, ajuste model_yaw_deg.
- A escala precisa ser calibrada para a altura configurada em player.body_height.
- O rig deve ter um AnimationPlayer em qualquer nível descendente.

## Configuração opcional no JSON

Dentro de visual em game/data/characters/<id>.json:

~~~json
{
  "model_path": "res://assets/models/players/isagi.glb",
  "model_scale": 1.0,
  "model_offset_y": 0.0,
  "model_yaw_deg": 0.0,
  "model_animations": {
    "idle": "Idle",
    "run": "Run",
    "sprint": "Sprint",
    "kick": "Kick",
    "charge": "Idle",
    "jump": "Jump",
    "slide": "Slide"
  }
}
~~~

Os nomes dos clipes devem corresponder exatamente aos nomes existentes no AnimationPlayer importado. Se model_path for omitido, o jogo procura automaticamente res://assets/models/players/<id>.glb.

## Orçamento e validação visual

- Para Android, use como ponto de partida 10k–50k faces por modelo, conforme a faixa web/mobile indicada na documentação Tripo. Reduza mais se a cena tiver vários jogadores visíveis ao mesmo tempo.
- Prefira uma textura atlas por personagem e evite materiais separados por pequenos detalhes.
- Teste o mesmo personagem em qualidade Baixa, Média e Alta; confira especialmente o custo de sombra e transparência.
- Verifique escala, orientação, pés no chão, colisão, ponto de contato com a bola, nome sobre a cabeça e anel de equipe.
- Teste idle, corrida, sprint, chute, salto, carrinho, queda e despertar. O modelo visual não deve alterar o CharacterBody3D, o collider ou a física da bola.
- Execute smoke_test.gd e systems_test.gd antes de integrar os modelos na main.

## Limites conhecidos

O pipeline não gera modelos, rig ou animações sozinho. Tripo é usado para produzir os assets; depois, os GLBs precisam ser importados e testados. O modelo procedural continua sendo o fallback para qualquer arquivo ausente/inválido. A API Tripo requer uma chave privada; não coloque essa chave em scripts, no JSON, no histórico do Git ou em mensagens. Se futuramente houver automação por API, use um secret do ambiente de build e não exponha a chave ao cliente do jogo.
