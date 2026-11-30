# Modelo de reconhecimento facial

O app espera um modelo TFLite nesta pasta, com este nome:

```
app/assets/modelos/mobilefacenet.tflite
```

O arquivo não vem com o repositório (veja o `.gitignore` do app e o [ADR 0005](../../../docs/adr/0005-reconhecimento-facial.md)). Sem o arquivo, o app compila e funciona: a tela inicial mostra "Modelo ausente", e os botões de cadastro e check-in ficam desligados.

## Como instalar o modelo

1. Obtenha um modelo MobileFaceNet no formato TFLite (veja "Onde obter").
2. Confira a licença do modelo (veja "Licença").
3. Confira se o modelo tem o formato da seção "Formato esperado".
4. Copie o arquivo para esta pasta com o nome `mobilefacenet.tflite`.
5. Gere o app de novo: `flutter run --flavor dev` dentro de `app/`. Um hot reload não basta, porque o arquivo entra no pacote do app.
6. Na tela inicial, confira a linha "Modelo de reconhecimento: Pronto".
7. Faça um cadastro e um check-in. No flavor `dev`, o resultado mostra a similaridade.

Se o app mostrar "Modelo inválido", a mensagem diz o formato que o app recebeu.

## Formato esperado

| Item | Valor |
| --- | --- |
| Formato | TFLite (`.tflite`), em `float32`. Um modelo quantizado (`uint8` ou `int8`) não funciona sem mudar o código. |
| Entrada | `[1, N, N, 3]` (NHWC), RGB. `N` costuma ser 112. O app lê `N` do arquivo e pede o recorte com esse tamanho ao Kotlin. |
| Pixels | `(pixel - 127,5) / 128` (`NormalizacaoDePixels` no `_core`). |
| Alinhamento | Olhos no gabarito do InsightFace (`arcface_dst`): (38,29; 51,70) e (73,53; 51,50) em 112 x 112. |
| Saída | `[1, D]` em `float32`. `D` costuma ser 128 ou 192. O app lê `D` do arquivo e normaliza o vetor (L2). |

Se o seu modelo usar outra normalização ou a ordem BGR, mude os parâmetros de `GeradorDeEmbeddingTflite.carregar` no `modeloProvider` (`app/lib/src/providers.dart`). Uma normalização errada não dá erro: ela só piora a similaridade.

## Onde obter

Estas são origens comuns. Elas mudam com o tempo: confira a página de cada projeto no dia em que você baixar.

- **MobileFaceNet_TF** (GitHub, `sirius-ai/MobileFaceNet_TF`): implementação em TensorFlow com um modelo treinado. Converta para TFLite com o `tf.lite.TFLiteConverter`.
- **InsightFace** (GitHub, `deepinsight/insightface`): o "model zoo" tem modelos MobileFaceNet em ONNX. Converta para TFLite (por exemplo, com o `onnx2tf`). Confira a entrada (NCHW ou NHWC) depois da conversão.
- **Projetos de exemplo** Android ou Flutter de reconhecimento facial que trazem um `mobile_face_net.tflite`. Confira de onde o arquivo veio antes de usar.
- **Treinar o seu modelo** com o código do MobileFaceNet ou do InsightFace.

## Licença

Confira 3 coisas antes de usar o modelo:

1. **A licença do código** do repositório.
2. **A licença dos pesos** (o arquivo do modelo). Ela pode ser diferente da licença do código. Por exemplo, o README do InsightFace diz que os modelos treinados são só para pesquisa não comercial.
3. **Os dados de treino.** Muitos modelos usam o MS1M (derivado do MS-Celeb-1M). A Microsoft retirou o MS-Celeb-1M do ar em 2019. Confira se o uso que você quer fazer é permitido.

Este é um app de estudo. Não publique o app com um modelo sem a licença certa.

## Calibração

O limiar padrão (similaridade de cosseno 0,5) é só um ponto de partida. Calibre o limiar com o seu modelo e as suas fotos. O passo a passo está no [ADR 0005](../../../docs/adr/0005-reconhecimento-facial.md).
