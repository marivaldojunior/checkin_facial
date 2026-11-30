# ADR 0005 — Reconhecimento facial: recorte no Kotlin, embedding no Dart

- **Status:** aceito
- **Data:** 2026-11-30

## Contexto

A Fase 4 pede o reconhecimento: o cadastro do rosto, a geração do embedding e a comparação 1:1. O plano diz: "Neste app, a IA roda no lado Dart". O Kotlin já entrega os dados crus da detecção (ADR 0001 a 0004). Faltam 6 decisões:

1. Onde recortar e alinhar o rosto, e onde rodar o modelo.
2. Como rodar o modelo sem travar a UI.
3. Como comparar, e com que limiar.
4. Como cadastrar (quantas amostras e o que guardar).
5. Como cumprir a LGPD (consentimento, armazenamento e exclusão).
6. Como o app funciona sem o arquivo do modelo, que não vem com o repositório.

## Decisão

### 1. O Kotlin recorta, o Dart gera o embedding e decide

| Dart | Kotlin |
| --- | --- |
| `FluxoBiometrico` (máquina de estados), comparação, limiar, cadastro | Recorte e alinhamento do rosto, **só no momento da captura** |
| `GeradorDeEmbeddingTflite` (TFLite num isolate) | YUV → RGB só nos pixels do recorte |
| Tamanho da entrada e gabarito dos olhos (vêm do modelo) | Aplica o gabarito que recebe |

- O Dart pede a captura com `capturarRosto(PedidoDeRecorteMsg)`. O pedido leva o tamanho da entrada (o gerador lê do modelo) e a posição dos olhos no recorte (o gabarito `arcface_dst` do InsightFace).
- O Kotlin responde no **próximo frame** com o frame inteiro (`FrameDeRostosMsg`) e os bytes RGB crus do rosto principal. O Kotlin não decide se a captura serve. O Dart confere o frame com as regras de sempre: 1 rosto, o mesmo `idDeRastreio` da prova de vida e a qualidade.
- O recorte é **uma conta só, de trás para a frente**: para cada pixel do recorte 112x112, a transformação de semelhança (giro, escala e posição pelos olhos) acha o ponto na imagem em pé. A rotação inversa leva o ponto ao buffer bruto. A conta lê o YUV ali e converte para RGB (BT.601 de faixa cheia). São 12.544 pixels, menos de 2 ms.
- Os olhos vêm do centro do contorno `FaceContour.LEFT_EYE` e `RIGHT_EYE`, que já está ligado. Os landmarks `FaceLandmark` pediriam o `LANDMARK_MODE_ALL` em todo frame.

**Desvio do plano:** o recorte não usa a caixa do ML Kit com uma margem. A caixa do modo `FAST` muda de tamanho entre frames e não marca a escala que o modelo viu no treino. No gabarito, a distância entre os olhos define a escala, e a margem em volta do rosto vem do próprio gabarito. O MobileFaceNet e o ArcFace treinam com rostos alinhados por pontos do rosto num gabarito fixo de 112x112. Um rosto girado ou deslocado sai do que a rede viu no treino, e a similaridade da mesma pessoa cai.

Fontes:
- Chen et al., "MobileFaceNets", CCBR 2018 (arXiv:1804.07573).
- Deng et al., "ArcFace", CVPR 2019 (arXiv:1801.07698), seção sobre o pré-processamento (recortes 112x112 com 5 pontos).
- `face_align.py` do InsightFace: https://github.com/deepinsight/insightface/blob/master/python-package/insightface/utils/face_align.py

Alternativas descartadas:
- **Converter o frame inteiro para RGB** (1,2 milhão de pixels) e girar um `Bitmap`: 100 vezes mais pixels e um `Bitmap` de cerca de 4,9 MB por captura.
- **`ImageProxy.toBitmap()`**: rápido, mas também cria o `Bitmap` do frame inteiro e mais um `Bitmap` para o giro.
- **Recortar em todo frame:** a detecção e a prova não usam pixels. O recorte só serve na captura.
- **Rodar o modelo no Kotlin:** contraria o plano do app ("a IA roda no Dart").

### 2. Um isolate de vida longa

O `Interpreter.invoke` é uma chamada FFI síncrona. Na UI, ela trava o preview. O `GeradorDeEmbeddingTflite` abre o modelo **uma vez** num isolate próprio (`Isolate.spawn`). Cada pedido manda só o recorte (37 KB). O isolate prepara a entrada, roda o modelo e devolve o vetor cru. A normalização L2 fica no `_core`.

| Opção | Problema |
| --- | --- |
| `Isolate.run` a cada embedding | Abre o modelo de novo a cada chamada. Isso custa mais que a inferência, e o cadastro faz 3 seguidas. |
| `Interpreter.fromAddress` com `Isolate.run` | O interpretador nasce na UI (criação síncrona) e o objeto nativo fica sem dono claro entre os isolates. |
| `IsolateInterpreter` do `tflite_flutter` | Também pede o interpretador criado na UI, e o preparo da entrada fica na UI. |
| **Isolate de vida longa (escolhido)** | Mais código (portas e protocolo). O modelo ocupa memória enquanto a tela está aberta. |

O `modeloProvider` é `autoDispose`: ao sair da tela, o isolate fecha o interpretador e sai. Armadilha: um `Isolate.kill` logo depois do pedido de fechar mataria o isolate antes de ele fechar o interpretador, e a memória nativa do TFLite vazaria.

### 3. Similaridade de cosseno com limiar 0,5

- Os vetores são normalizados (L2). A similaridade de cosseno vira um produto escalar. A distância de cosseno é `1 - s`, e a distância euclidiana² é `2 - 2s`.
- O resultado é `sealed`: `MesmaPessoa`, `OutraPessoa` ou `ComparacaoIndisponivel` (sem cadastro, cadastro ilegível, modelo ausente, modelo diferente ou falha no modelo). "Indisponível" não é "outra pessoa".
- O limiar padrão é **0,5** (`ComparadorDeRostos.limiarPadrao`). Com perda angular, pares de pessoas diferentes ficam perto de 0, e pares da mesma pessoa ficam bem acima. Muitas implementações abertas do MobileFaceNet usam a distância euclidiana perto de 1,0 nos vetores normalizados, o mesmo número. **Este valor não vem de um artigo.**
- O cadastro guarda o id do modelo (tamanho + FNV-1a do arquivo). Um vetor de outro modelo não se compara.
- A similaridade aparece só no flavor `dev`. No `prod`, o número ajudaria a ajustar um ataque.

### 4. Cadastro com 3 amostras e a média normalizada

- O cadastro passa pela qualidade e pela prova de vida, como o check-in. É no cadastro que o rosto fica ligado à pessoa: sem a prova, uma foto de outra pessoa viraria o cadastro.
- Depois da prova, o fluxo espera a qualidade estável de novo antes de cada amostra. Isso espaça as amostras (cerca de 0,3 s) sem um timer.
- O app guarda **1 vetor**: a média das 3 amostras normalizadas, normalizada de novo. É o mínimo de dado biométrico (LGPD, art. 6º, III). Com a perda angular, a média estima o centro da pessoa na esfera.
- Alternativa descartada: guardar as 3 amostras e aceitar pela maior similaridade. Aceita mais variação, mas guarda 3 vetores, e uma amostra ruim pode aceitar sozinha uma pessoa parecida.
- A consistência (a menor similaridade entre 2 amostras) precisa passar no limiar. Senão, o cadastro é recusado. Isso pega um recorte ruim antes de ele virar a média.

### 5. LGPD e armazenamento

- **Termo de consentimento** antes do cadastro, numa tela própria, com uma caixa que a pessoa marca (art. 11, I: "de forma específica e destacada"). O texto diz o que é guardado, para quê, onde, por quanto tempo, como excluir e o limite contra vídeo.
- A **data do consentimento** fica no cadastro (art. 8º, § 2º: o controlador prova o consentimento). O cadastro só abre com essa data: o `PedidoDoFluxo.cadastro` exige a data, e só o termo cria o pedido.
- **Só o vetor.** A imagem do recorte vive só na memória, entre o Kotlin e o modelo. O JSON gravado tem a versão do formato, o modelo, as amostras, as datas e o vetor.
- **Cifrado** com o `flutter_secure_storage` 11 (AES-GCM, com a chave embrulhada por uma chave RSA do Android Keystore).
- **Sem backup:** `android:allowBackup="false"`. A chave do Keystore não vai no backup, e o vetor não deve sair do aparelho.
- **Exclusão** na tela inicial, com confirmação (art. 18, VI). Ela apaga o vetor e a data do consentimento.

### 6. O modelo fica fora do repositório

- O app espera `app/assets/modelos/mobilefacenet.tflite`. O `pubspec.yaml` declara a **pasta**, e não o arquivo: assim o build passa sem o modelo.
- O `.gitignore` do app ignora `/assets/modelos/*.tflite`. O arquivo tem alguns MB e uma licença própria, que pode proibir a redistribuição.
- Sem o arquivo, a tela inicial mostra "Modelo ausente" e desliga o cadastro e o check-in. A tela do fluxo também mostra o aviso e não liga a câmera.
- O `assets/modelos/README.md` diz onde obter o modelo, a licença a conferir, o formato da entrada e da saída e a normalização.

## Compatibilidade do `tflite_flutter` 0.12.1 com o AGP 9

O `tflite_flutter` 0.12.1 (LiteRT 1.4.0) resolve com o Flutter 3.50.1. O build quebrou por 2 motivos, corrigidos só para esse módulo em `app/android/build.gradle.kts`:

1. **Alvo da JVM.** O plugin compila o Java com o alvo 11. Com `android.builtInKotlin=false`, o Flutter aplica o `kotlin-android` nos plugins, e o Kotlin usa o JDK do Gradle (25). A validação do Kotlin para o build. A correção põe o Kotlin do plugin no alvo 11.
2. **Cache incremental no Windows.** O código do plugin fica no cache do pub (`C:`), e o build fica no projeto (`D:`). A compilação incremental do Kotlin falha com "this and base files have different roots". O `incremental = false` da tarefa não resolve com o Build Tools API. A correção põe `kotlin.incremental=false` no `extra` do módulo.

Remova os 2 ajustes quando o plugin declarar o alvo da JVM e o Kotlin corrigir o caminho relativo.

## Calibração do limiar (a fazer)

Calibre com o **seu** modelo e com capturas do **próprio app**. Fotos de outra câmera passam por outra cor e outro alinhamento.

1. Instale o modelo e rode o flavor `dev`.
2. Faça o cadastro com luz boa.
3. Faça pelo menos 20 check-ins com você mesmo em condições diferentes: luz da janela, luz fraca, de óculos, outro horário e outro dia.
4. Anote a similaridade de cada um. Estes são os pares **genuínos**.
5. Peça a pelo menos 5 pessoas para fazer check-in contra o seu cadastro. Se possível, inclua pessoas parecidas com você.
6. Anote a similaridade de cada uma. Estes são os pares **impostores**.
7. Escolha o limiar acima da maior similaridade impostora, com uma folga.
8. Confira quantos pares genuínos ficam abaixo do limiar. Esta é a taxa de falsa rejeição.
9. Se as 2 faixas se sobrepõem, prefira zero falso aceite, e melhore a captura (luz, distância) para subir os genuínos.
10. Mude o `limiarProvider` em `app/lib/src/providers.dart`.

Com muitas fotos, faça a mesma conta fora do app (com o mesmo alinhamento e a mesma normalização) e trace a curva ROC. Escolha o limiar pela taxa de falso aceite que você aceita (por exemplo, 0,1%).

## Limite contra ataques com vídeo

**Esta solução não resiste a vídeo.** A prova de vida pede 3 ações aleatórias, mas:

- um vídeo feito na hora, com outra pessoa a fazer as ações, passa;
- uma tela com o rosto (ou uma máscara) que pisca, sorri e vira a cabeça pode passar;
- o `idDeRastreio` só garante que o rosto não sumiu do quadro. Ele não garante que o rosto é real.

O app não tem detecção de ataque de apresentação (PAD, ISO/IEC 30107): textura, profundidade, reflexo da tela ou luz ativa. Não use este app para controle de acesso real.

## Consequências

- O `FluxoBiometrico` roda com `dart test`, com fakes do capturador, do gerador e do repositório.
- O recorte tem testes JVM (`RecorteDeRostoTest`): a inversa da rotação nas 4 rotações, o alinhamento pelos olhos, a cor BT.601 com `pixelStride` 2 e a interpolação bilinear. Rode com `./gradlew :checkin_facial_native:testDebugUnitTest` em `app/android`.
- **Confira no aparelho:**
  - o recorte (olhos na posição do gabarito, sem espelho e na rotação certa);
  - a ordem RGB e a normalização do seu modelo;
  - o tempo da inferência no isolate e o tempo do recorte;
  - se a chave do Keystore abre o cadastro depois de reiniciar o aparelho;
  - a similaridade típica (veja a calibração).
