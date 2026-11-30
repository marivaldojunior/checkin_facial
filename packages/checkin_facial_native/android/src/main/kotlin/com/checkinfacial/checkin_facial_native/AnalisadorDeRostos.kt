package com.checkinfacial.checkin_facial_native

import androidx.camera.core.ExperimentalGetImage
import androidx.camera.core.ImageProxy
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceContour
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions

/**
 * Detecta rostos com o ML Kit e envia, por rosto: caixa, ângulos de Euler,
 * probabilidades (sorriso, olhos abertos) e o contorno.
 *
 * Escolhas das opções:
 *
 * - `PERFORMANCE_MODE_FAST`: a prova de vida (Fase 2) precisa de muitos
 *   frames por segundo para perceber uma piscada, que dura cerca de 100 a
 *   400 ms. O modo `ACCURATE` é mais preciso e mais lento.
 * - `CLASSIFICATION_MODE_ALL`: liga as probabilidades de sorriso e de olhos
 *   abertos, a base dos desafios "sorria" e "pisque".
 * - `CONTOUR_MODE_ALL`: o contorno sai só do rosto principal (o maior). Ele
 *   serve para o recorte e o alinhamento do rosto na Fase 4.
 * - `enableTracking()`: mantém o mesmo ID para o mesmo rosto entre frames.
 *   A Fase 2 usa o ID para garantir que o desafio foi feito pela mesma pessoa.
 *
 * Coordenadas: este analisador **não** faz conta nenhuma. Ele envia ao Dart
 * os fatos do frame:
 * - o tamanho bruto do buffer (`ImageProxy.width/height`, no referencial do
 *   sensor, que costuma ficar "deitado");
 * - a `rotationDegrees` do frame;
 * - a lente e a resolução do Preview (de [InfoDoVinculo]).
 *
 * As caixas e os contornos, porém, já vêm "em pé": o ML Kit recebe a
 * rotação e devolve as coordenadas na imagem girada. A documentação do
 * `MlKitAnalyzer` do CameraX diz isso com todas as letras: no
 * `COORDINATE_SYSTEM_ORIGINAL`, o referencial do ML Kit é o buffer com a
 * rotação aplicada. Com a altura `h` e a rotação 90°, o (0, 0) do resultado
 * é o pixel (0, h) do buffer.
 * Fonte: https://developer.android.com/reference/androidx/camera/mlkit/vision/MlKitAnalyzer
 * (construtor). O guia do Face Detection só fala em "coordenadas na imagem
 * de entrada": https://developers.google.com/ml-kit/vision/face-detection/android
 *
 * Por que não passar rotação 0 ao ML Kit, para receber coordenadas brutas:
 * o detector de rosto procura rostos em pé. Com a imagem deitada, ele perde
 * o rosto ou erra os ângulos.
 *
 * Câmera frontal: as coordenadas e os ângulos do ML Kit **não** são
 * espelhados, mas o preview é. O Dart espelha só o desenho
 * (`ConversorDeCoordenadas`). O ângulo Y vai cru: veja o comentário em
 * `LimiaresProvaDeVida.sinalYParaEsquerda` no `_core`.
 *
 * Fase 3: cada frame leva também a luminância média (veja [luminanciaMedia]).
 * O número vai cru. O Dart decide o que é "pouca luz".
 */
@androidx.annotation.OptIn(markerClass = [ExperimentalGetImage::class])
internal class AnalisadorDeRostos(
    private val emitir: (FrameDeRostosMsg) -> Unit,
) : AnalisadorDeCamera {

    @Volatile var pausado: Boolean = false

    private val detector = FaceDetection.getClient(
        FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
            .setClassificationMode(FaceDetectorOptions.CLASSIFICATION_MODE_ALL)
            .setContourMode(FaceDetectorOptions.CONTOUR_MODE_ALL)
            .enableTracking()
            .build(),
    )

    override fun analisar(imagem: ImageProxy, info: InfoDoVinculo) {
        val mediaImage = imagem.image
        if (pausado || mediaImage == null) {
            imagem.close()
            return
        }
        // Lidos aqui, na thread de análise: o ImageProxy fecha antes de o
        // Dart receber o frame.
        //
        // O tamanho vai bruto, sem trocar a largura com a altura. A base
        // antiga trocava os 2 em 90/270 aqui, e o Dart não sabia mais a
        // rotação do frame. Agora o Dart calcula o tamanho em pé (para a
        // qualidade) e a conta da tela com a mesma rotação.
        val rotacao = imagem.imageInfo.rotationDegrees
        val largura = imagem.width
        val altura = imagem.height
        val resolucaoPreview = info.resolucaoPreview
        // Mede a luz aqui, antes do ML Kit e na thread de análise: a imagem
        // ainda está aberta, e o `close()` só acontece no fim do `process`.
        // A média não depende da rotação, então usa o frame como ele vem.
        val luz = luminanciaMedia(imagem)

        detector.process(InputImage.fromMediaImage(mediaImage, rotacao))
            .addOnSuccessListener { rostos ->
                if (pausado) return@addOnSuccessListener
                // Um frame sem rostos também vai para o Dart: ele limpa o
                // overlay e a qualidade recusa com "sem rosto".
                emitir(
                    FrameDeRostosMsg(
                        larguraBruta = largura.toLong(),
                        alturaBruta = altura.toLong(),
                        rotacaoGraus = rotacao.toLong(),
                        lenteFrontal = info.lenteFrontal,
                        larguraPreview = resolucaoPreview?.width?.toLong(),
                        alturaPreview = resolucaoPreview?.height?.toLong(),
                        rostos = rostos.map { rosto ->
                            val caixa = rosto.boundingBox
                            RostoMsg(
                                retangulo = RetanguloMsg(
                                    esquerda = caixa.left.toDouble(),
                                    topo = caixa.top.toDouble(),
                                    direita = caixa.right.toDouble(),
                                    base = caixa.bottom.toDouble(),
                                ),
                                anguloX = rosto.headEulerAngleX.toDouble(),
                                anguloY = rosto.headEulerAngleY.toDouble(),
                                anguloZ = rosto.headEulerAngleZ.toDouble(),
                                contorno = rosto.getContour(FaceContour.FACE)?.points
                                    ?.map { PontoMsg(it.x.toDouble(), it.y.toDouble()) }
                                    ?: emptyList(),
                                probabilidadeSorriso = rosto.smilingProbability?.toDouble(),
                                probabilidadeOlhoEsquerdoAberto =
                                    rosto.leftEyeOpenProbability?.toDouble(),
                                probabilidadeOlhoDireitoAberto =
                                    rosto.rightEyeOpenProbability?.toDouble(),
                                idDeRastreio = rosto.trackingId?.toLong(),
                            )
                        },
                        timestampMs = System.currentTimeMillis(),
                        luminanciaMedia = luz,
                    ),
                )
            }
            // O ImageProxy só fecha depois do ML Kit: o InputImage usa o
            // mesmo buffer.
            .addOnCompleteListener { imagem.close() }
    }

    fun fechar() = detector.close()
}
