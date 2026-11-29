# ADR 0002 — Prova de vida como máquina de estados em Dart puro

- **Status:** aceito
- **Data:** 2026-11-29

## Contexto

A Fase 2 pede uma prova de vida: o app pede 3 ações (piscar, sorrir, virar a cabeça) para confirmar que uma pessoa real está na frente da câmera. O ML Kit já entrega, por frame, as probabilidades de olhos abertos e de sorriso, os ângulos de Euler e o ID de rastreio do rosto (Fase 1). Falta decidir onde fica a regra e como testar sem aparelho.

## Decisão

1. A regra fica no `_core`, na classe `ProvaDeVida`. O Kotlin não muda: ele só entrega os dados crus de cada frame.
2. Os estados são uma `sealed class` (`EstadoProvaDeVida`): `AguardandoRosto`, `DesafioEmAndamento`, `Aprovado` e `Reprovado(motivo)`. A tela usa um `switch` exaustivo, e um estado novo quebra a compilação até a tela tratar o caso.
3. Cada desafio tem um detector próprio (`DetectorDeDesafio`), com estado interno. A máquina cria um detector novo a cada desafio, para que um frame do desafio anterior não conte no próximo.
4. O sorteio usa sempre os 3 tipos (piscar, sorrir, virar a cabeça com o lado sorteado), em ordem aleatória. O padrão é o `Random.secure()`.
5. O prazo vale para cada desafio. Ele só começa quando o desafio aparece na tela.
6. A ordem das verificações em cada frame é: prazo → mais de 1 rosto → troca de rosto → desafio. Um frame atrasado ou suspeito nunca conclui um desafio.
7. O `Random` e o relógio são injetáveis. Os testes usam uma semente fixa e um relógio manual.
8. No app, um `Notifier` (`ProvaDeVidaController`) liga a máquina aos frames e a um timer de 250 ms. O timer existe porque o prazo precisa vencer mesmo sem frames.

## Limiares (ponto de partida, calibrar no aparelho)

| Constante | Valor | Por quê |
| --- | --- | --- |
| `olhoAberto` / `olhoFechado` | 0,7 / 0,3 | Histerese: um valor no meio não muda a fase da piscada. |
| `sorriso` | 0,8 | Um rosto neutro fica abaixo de 0,2. |
| `framesComSorriso` | 3 | Um frame isolado pode ser ruído. |
| `anguloCabeca` | 25° | Movimento claro, longe do limite em que o ML Kit perde o rosto. |
| `sinalYParaEsquerda` | 1 | Pela documentação do ML Kit. **Confira no aparelho.** |

## Consequências

- A regra inteira roda com `dart test`, com sequências de frames sintéticas.
- **Confira no aparelho** se o `idDeRastreio` vem preenchido. A documentação do ML Kit avisa que o rastreio com o contorno ligado pode não funcionar. Com o ID nulo, a prova não reprova por troca de rosto: a proteção fica sem efeito.
- Se o rosto sair do quadro e voltar, o ML Kit dá um ID novo e a prova reprova. É de propósito: sem o rastreio contínuo, não dá para garantir que é a mesma pessoa.
- Limite conhecido: esta prova de vida é simples. Uma foto passa no desafio "sorrir" sozinho, e um vídeo feito na hora pode passar na prova inteira. A ordem aleatória só dificulta um vídeo gravado antes.
