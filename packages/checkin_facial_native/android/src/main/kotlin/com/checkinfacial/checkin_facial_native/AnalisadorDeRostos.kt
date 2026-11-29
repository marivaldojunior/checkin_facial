package com.checkinfacial.checkin_facial_native

import androidx.camera.core.ExperimentalGetImage
import androidx.camera.core.ImageAnalysis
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
 * Câmera frontal: as caixas do ML Kit **não** são espelhadas, mas o preview é.
 * O Dart espelha o eixo X na hora de desenhar (`ConversorDeCoordenadas`).
 *
 * Fase 3: cada frame leva também a luminância média (veja [luminanciaMedia]).
 * O número vai cru. O Dart decide o que é "pouca luz".
 */
@androidx.annotation.OptIn(markerClass = [ExperimentalGetImage::class])
internal class AnalisadorDeRostos(
    private val emitir: (FrameDeRostosMsg) -> Unit,
) : ImageAnalysis.Analyzer {

    @Volatile var pausado: Boolean = false

    private val detector = FaceDetection.getClient(
        FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
            .setClassificationMode(FaceDetectorOptions.CLASSIFICATION_MODE_ALL)
            .setContourMode(FaceDetectorOptions.CONTOUR_MODE_ALL)
            .enableTracking()
            .build(),
    )

    override fun analyze(imageProxy: ImageProxy) {
        val mediaImage = imageProxy.image
        if (pausado || mediaImage == null) {
            imageProxy.close()
            return
        }
        val rotacao = imageProxy.imageInfo.rotationDegrees
        val emPe = rotacao == 90 || rotacao == 270
        val largura = if (emPe) imageProxy.height else imageProxy.width
        val altura = if (emPe) imageProxy.width else imageProxy.height
        // Mede a luz aqui, antes do ML Kit e na thread de análise: a imagem
        // ainda está aberta, e o `close()` só acontece no fim do `process`.
        // A média não depende da rotação, então usa o frame como ele vem.
        val luz = luminanciaMedia(imageProxy)

        detector.process(InputImage.fromMediaImage(mediaImage, rotacao))
            .addOnSuccessListener { rostos ->
                if (pausado) return@addOnSuccessListener
                emitir(
                    FrameDeRostosMsg(
                        larguraImagem = largura.toLong(),
                        alturaImagem = altura.toLong(),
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
            .addOnCompleteListener { imageProxy.close() }
    }

    fun fechar() = detector.close()
}
