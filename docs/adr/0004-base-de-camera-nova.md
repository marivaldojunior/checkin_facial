# ADR 0004 — Base de câmera nova, copiada do App 2, adaptada ao rosto

- **Status:** aceito
- **Data:** 2026-11-29

## Contexto

A Fase 2 do App 2 (`tradutor_visual`, commit `45552e8`) corrigiu as coordenadas em todas as rotações. A decisão e as alternativas estão no [ADR 0002 do `tradutor_visual`](../../../tradutor_visual/docs/adr/0002-coordenadas-no-dart.md) ("A conta de coordenadas fica no Dart puro, com os fatos crus de cada frame").

Este app usava a base antiga da Fase 1 do App 2:

- O Kotlin trocava a largura com a altura em 90/270 e não enviava a rotação. O Dart não sabia mais em que rotação o frame estava.
- O espelho era aplicado no X da tela, no fim da conta. Isso só acertava em `FILL_CENTER` e com o tamanho em pé já trocado.
- O `targetRotation` não acompanhava o giro do aparelho. A `FlutterActivity` não é recriada ao girar, e o giro de 180° não gera `onConfigurationChanged`.
- O preview não tinha o número do vínculo. Um `dispose` atrasado podia desligar a câmera da tela nova.

## Decisão

1. **Copiar a base do App 2 sem mudar a regra.** O `CameraController` (com o `DisplayListener`, o `AnalisadorDeCamera`, o `InfoDoVinculo`, os contadores `vinculoAtual` e `abertura`), a `CameraPreviewFactory` (com o `scaleType` guardado) e o `ConversorDeCoordenadas` com os testes em tabela são cópias. Os comentários de lá foram copiados e adaptados ao rosto. Mude as 2 cópias juntas.
2. **O Kotlin envia os fatos crus.** O `AnalisadorDeRostos` envia o tamanho bruto do buffer, a `rotationDegrees`, a lente e a resolução do Preview. A luminância continua a ser medida antes do ML Kit, com a imagem aberta.
3. **A frontal é o padrão e continua fixa.** O `CameraController` começa com `lenteFrontal = true`. O app não tem botão de troca. Ao abrir uma tela com câmera, o Dart manda a frontal e o modo do preview (`sincronizar`), para um hot restart não deixar os 2 lados diferentes. A lente vai em cada frame, e o espelho do desenho usa a lente do frame, como no App 2.
4. **Os contornos passam pela mesma conta da caixa.** A caixa e o contorno do ML Kit vêm no referencial da imagem em pé, porque o `InputImage` recebe a rotação. O `ConversorDeCoordenadas.contornoParaTela` converte cada ponto com `pontoEmPeParaTela`, a mesma conta da caixa.
5. **O sinal do ângulo Y não muda com o espelho.** O espelho é só do desenho. O desafio "vire a cabeça" (`DetectorDeVirada`) e a qualidade (`anguloMaximoY`) usam o valor cru do ML Kit, medido na imagem sem espelho. O `sinalYParaEsquerda` continua `1`.
6. **A qualidade usa o tamanho em pé.** A fração do rosto e a margem da borda usam `FrameDeRostos.larguraEmPe` e `alturaEmPe` (a largura e a altura trocadas em 90/270). A conta fica no `AvaliadorDeQualidade`, e não no adaptador do app: o frame continua com os fatos crus que o conversor usa.
7. **Um modo de depuração só.** O `Ambiente.mostrarDepuracao` (o flag que já existia) liga o painel único, a grade com os 4 cantos do buffer e o botão FILL/FIT. O painel junta a seção da qualidade (Fase 3) e a seção da câmera (App 2). A tela de detecção mostra só a seção da câmera, porque o rodapé dela já mostra os motivos da qualidade.

### Fontes do ML Kit

- O referencial em pé: a referência do `MlKitAnalyzer` do CameraX diz que, no `COORDINATE_SYSTEM_ORIGINAL`, o referencial do ML Kit é o buffer com a rotação aplicada. Com a altura `h` e a rotação 90°, o (0, 0) do resultado é o pixel (0, h) do buffer. Um teste do `_core` confere esse exemplo. https://developer.android.com/reference/androidx/camera/mlkit/vision/MlKitAnalyzer
- O guia do Face Detection só diz que as coordenadas estão "na imagem de entrada" e pede a rotação no `InputImage.fromMediaImage`. https://developers.google.com/ml-kit/vision/face-detection/android
- O sinal do Y: o Y é positivo quando o rosto olha para a direita da câmera. https://developers.google.com/ml-kit/vision/face-detection/face-detection-concepts

## O que muda no rosto, em relação ao App 2

| Ponto | App 2 (OCR) | App 3 (rosto) |
| --- | --- | --- |
| Lente | Traseira por padrão, com botão de troca | Frontal fixa, sem botão. O Dart só sincroniza. |
| O que é convertido | A caixa de cada bloco | A caixa e o contorno de cada rosto |
| Espelho | Só do desenho | Só do desenho. Os ângulos de Euler ficam crus (sinal do Y inalterado). |
| Tamanho em pé | Só na conta da tela | Também na qualidade (fração e margem da borda) |
| Depuração | Flag `ferramentasDeDepuracao` e um botão para ligar | O flag `mostrarDepuracao` que já existia, sempre ligado no `dev`, num painel único |

## Alternativas descartadas

- **Trocar a largura com a altura no adaptador do app** (`FonteDeRostosNativa`), para a qualidade não mudar. O frame perderia o tamanho bruto e a rotação, e o conversor precisaria de outro caminho para receber os 2. A conta em pé ficaria fora do `_core`, sem os testes em tabela.
- **Inverter o `sinalYParaEsquerda` por causa do espelho.** O espelho vem do `PreviewView`, e o ML Kit nunca vê a imagem espelhada. Inverter o sinal trocaria a esquerda com a direita do desafio.
- **Um segundo flag para a depuração da câmera** (como o `ferramentasDeDepuracao` do App 2). As 2 seções servem para a mesma tarefa no aparelho, e a fração do rosto depende da rotação mostrada na seção da câmera. Um segundo flag criaria combinações a testar sem ganho.
- **Um botão para ligar e desligar a depuração** (como no App 2). Na Fase 3, o painel da qualidade já aparecia sempre no `dev`, e os testes contam com isso. A grade fica fina e não esconde o rosto.

## Consequências

- Os testes em tabela do `_core` cobrem as 4 rotações, com e sem espelho, nos 2 modos, com a caixa e o contorno. A qualidade tem testes para a rotação 90 e 270 com um buffer deitado.
- Em paisagem, a largura em pé é maior (1280 em vez de 960). A mesma `fracaoMinimaDoRosto` pede um rosto maior, ou o celular mais perto. O check-in foi pensado em retrato.
- Em `FILL_CENTER`, a margem da borda usa a imagem inteira, e não a parte visível. Um rosto na faixa cortada pode passar na qualidade sem aparecer inteiro na tela. O painel de depuração mostra os rostos fora da tela.
- **Confira no aparelho**, no flavor `dev`:
  - o contorno sobre o rosto em retrato, nas 2 paisagens e em `FIT_CENTER` (a grade precisa coincidir com a borda do preview);
  - o sinal do Y ao virar a cabeça para a sua esquerda, em retrato e em paisagem;
  - a rotação do frame da frontal (o esperado é 270 em pé, 0 e 180 nas paisagens);
  - a resolução do Preview e da análise (as 2 em 4:3).
