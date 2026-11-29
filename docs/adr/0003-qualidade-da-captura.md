# ADR 0003 — Qualidade da captura como portão da prova de vida

- **Status:** aceito
- **Data:** 2026-11-29

## Contexto

A Fase 3 pede a recusa da captura com o rosto pequeno, inclinado ou com pouca luz. Um frame ruim atrapalha a prova de vida (Fase 2) e, depois, a comparação de rostos (Fase 4): com pouca luz ou com o rosto de lado, as probabilidades e os ângulos do ML Kit ficam instáveis.

Falta decidir 4 coisas: onde medir a luz, como evitar que a mensagem pisque, o que acontece com o desafio quando a qualidade cai e como tratar o desafio "vire a cabeça", que pede justamente um ângulo fora do limite.

## Decisão

1. **O Kotlin mede, o Dart decide.** O `AnalisadorDeRostos` envia a média do plano Y do frame (0 a 255), com 1 pixel a cada 8 colunas e linhas, e respeita o `rowStride` e o `pixelStride`. O limite de "pouca luz" fica no `_core`.
2. **O avaliador fica no `_core`** (`AvaliadorDeQualidade`), com os limites em `LimitesDeQualidade`. Os critérios são: 1 rosto só, luz mínima, fração mínima da largura, rosto longe das bordas e os ângulos X, Y e Z dentro dos limites. O resultado é uma `sealed class`: `QualidadeAprovada` ou `QualidadeRecusada(motivos)`. A ordem do enum `MotivoRecusa` é a prioridade da mensagem.
3. **Estabilidade assimétrica.** A qualidade fica aprovada só depois de 5 frames bons seguidos. 1 frame ruim recusa na hora. Enquanto os frames bons se acumulam, a recusa mantém os motivos do último frame ruim, para o texto da tela não trocar.
4. **A qualidade é um portão.** A prova só começa e só continua com a qualidade aprovada. Um frame ruim nunca chega ao detector do desafio.
5. **A perda de qualidade pausa o prazo e reinicia o detector.** O estado novo `DesafioPausado` congela o tempo restante do desafio. Na volta, o desafio recebe esse tempo e um detector novo: o progresso parcial (por exemplo, os olhos já fechados de uma piscada) é descartado.
6. **As pausas têm um limite: 10 s na prova inteira.** Quando a soma passa do limite, a prova reprova por `qualidadeInsuficiente`.
7. **A segurança vem antes da qualidade.** Com a prova em andamento ou pausada, 2 rostos ou a troca de rosto reprovam, e não só pausam. Antes do início, 2 rostos são só um motivo de recusa.
8. **No desafio "vire a cabeça", o limite do ângulo Y fica desligado** (`permitirGiroLateral`). Os outros critérios continuam a valer.
9. **Depuração no `dev`.** A prova de vida mostra a luz, a fração do rosto, os ângulos, os motivos do frame e a estabilidade (`Ambiente.mostrarDepuracao`). A tela de detecção mostra a luz e os motivos.

### Pausar ou reiniciar o desafio

| Opção | Vantagem | Problema |
| --- | --- | --- |
| O prazo continua (como na Fase 2) | Simples. Não dá tempo extra a ninguém. | A pessoa perde tempo enquanto a tela pede para ela se aproximar. Uma sombra reprova a prova. |
| Reiniciar o desafio (prazo cheio) | A pessoa recebe o tempo inteiro de novo. | Cada perda de qualidade dá mais 8 s. Uma pessoa mal-intencionada pode tampar a câmera e ganhar tempo sem limite. |
| **Pausar o prazo, com um limite total (escolhida)** | A pessoa não perde tempo por um problema de luz ou de posição. O tempo extra tem um teto. | Tem um estado a mais e um número a mais para calibrar. |

O detector novo na volta fecha outra brecha: sem ele, um desafio poderia juntar um pedaço gravado antes da pausa com outro depois. O custo é pequeno: cada desafio leva menos de 1 s.

## Valores padrão (ponto de partida, calibrar no aparelho)

| Constante | Valor | Critério |
| --- | --- | --- |
| `fracaoMinimaDoRosto` | 0,30 da largura | O ML Kit pede 200x200 px para o contorno. Com 960 px de largura "em pé", 0,30 dá cerca de 290 px. |
| `margemDaBorda` | 5% | A caixa do ML Kit é justa (sem testa e cabelo). Encostar na borda quase sempre é corte. |
| `anguloMaximoY` | 15° | A ISO/IEC 19794-5 pede menos de 5°, mas o ML Kit no modo `FAST` varia alguns graus. 15° fica longe dos 25° do desafio. |
| `anguloMaximoZ` | 15° | O mesmo critério do Y. |
| `anguloMaximoX` | 20° | Mais largo: o celular fica abaixo dos olhos, e a câmera vê o rosto de baixo. |
| `luminanciaMinima` | 60 de 255 | A exposição automática deixa a média perto de 110 a 130. A média só cai com a exposição no limite. |
| `framesParaAprovar` | 5 | De 170 a 330 ms no modo `FAST`: curto para a pessoa, longo para filtrar 1 frame com ruído. |
| `tempoMaximoEmPausa` | 10 s | Dá para ajustar a posição algumas vezes. É pouco para procurar um trecho de vídeo. |

Alternativa descartada para a estabilidade: uma histerese nos limites (um valor para entrar e outro para sair, como os olhos na piscada da Fase 2). Ela pede 2 números por critério e não filtra o ruído que salta de um critério para outro. A contagem de frames resolve todos os critérios com 1 número.

## Consequências

- O avaliador e a integração rodam com `dart test`, com frames sintéticos. Os testes antigos da Fase 2 usam `framesParaAprovar: 1`, para continuar a testar só os desafios.
- A `ProvaDeVida` pede agora 5 frames bons para começar. Um frame sem rosto no meio do desafio pausa a prova, e não deixa mais o prazo correr.
- **Confira no aparelho:**
  - a média típica da luz numa sala normal, num lugar escuro e na frente de uma janela;
  - o ângulo X típico com o celular na mão;
  - a resolução real da análise (se cair para 640x480, a fração 0,30 dá só 144 px);
  - a taxa de frames real, para conferir o tempo dos 5 frames de estabilidade.
- Limite conhecido: a luz é a média do frame inteiro, não só do rosto. Um rosto escuro na frente de uma janela clara (contraluz) pode passar. Medir só a caixa do rosto pede a caixa do ML Kit no Kotlin, convertida de volta para a imagem sem rotação. Fica para depois, se a calibração mostrar que é preciso.
- Limite conhecido: não existe um limite de luz máxima (imagem estourada). A exposição automática costuma evitar isso dentro de casa.
- Sem a medida de luz (`luminanciaMedia` nula), o avaliador não recusa por luz. A fonte nativa sempre envia o valor; o `null` existe para os fakes.
