package com.checkinfacial.checkin_facial_native

import android.util.Log
import androidx.camera.core.ExperimentalGetImage
import androidx.camera.core.ImageProxy
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.Face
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
 *
 * Fase 4: [capturar] pede o recorte do rosto do próximo frame. O recorte
 * roda só nesse frame (veja `RecorteDeRosto.kt`).
 */
@androidx.annotation.OptIn(markerClass = [ExperimentalGetImage::class])
internal class AnalisadorDeRostos(
    private val emitir: (FrameDeRostosMsg) -> Unit,
) : AnalisadorDeCamera {

    /**
     * Com a análise pausada, os frames não vão ao Dart e uma captura
     * pendente falha na hora: ela nunca receberia um frame.
     */
    @Volatile var pausado: Boolean = false
        set(valor) {
            field = valor
            if (valor) cancelarCaptura("analise-pausada", "A análise foi pausada.")
        }

    /**
     * O pedido de captura que espera o próximo frame.
     *
     * Só a main thread lê e escreve este campo: o Pigeon chama [capturar] na
     * main thread, e os listeners do ML Kit rodam na main thread (o executor
     * padrão da `Task`). Por isso não precisa de trava.
     */
    private var capturaPendente: CapturaPendente? = null

    private class CapturaPendente(
        val gabarito: Gabarito,
        val responder: (Result<CapturaDeRostoMsg>) -> Unit,
    )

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
        // Mede a luz aqui, antes do ML Kit e na thread de análise: a imagem
        // ainda está aberta, e o `close()` só acontece no fim do `process`.
        // A média não depende da rotação, então usa o frame como ele vem.
        val luz = luminanciaMedia(imagem)

        detector.process(InputImage.fromMediaImage(mediaImage, rotacao))
            // Um listener só, com o `close()` no `finally`. O recorte da
            // captura lê os planos da imagem, e ela precisa continuar aberta
            // até o fim. Com 2 listeners (um de sucesso e outro para fechar),
            // a imagem aberta dependeria da ordem de registro dos listeners.
            .addOnCompleteListener { tarefa ->
                try {
                    if (!pausado && tarefa.isSuccessful) {
                        val rostos = tarefa.result
                        val frame = montarFrame(rostos, largura, altura, rotacao, info, luz)
                        // Um frame sem rostos também vai para o Dart: ele
                        // limpa o overlay e a qualidade recusa com "sem rosto".
                        emitir(frame)
                        responderCaptura(frame, rostos, imagem, rotacao)
                    }
                } finally {
                    // O ImageProxy só fecha depois do ML Kit: o InputImage
                    // usa o mesmo buffer.
                    imagem.close()
                }
            }
    }

    /**
     * Pede o recorte do rosto principal do **próximo** frame analisado.
     *
     * Por que o próximo frame, e não o último já enviado ao Dart: o último
     * já foi fechado (o `ImageProxy` volta para a câmera). Guardar uma cópia
     * de cada frame só para uma captura eventual custaria memória em todo
     * frame. O próximo chega em cerca de 50 ms.
     *
     * Um pedido novo substitui o anterior, que falha. Assim nenhum
     * `callback` fica sem resposta.
     */
    fun capturar(pedido: PedidoDeRecorteMsg, responder: (Result<CapturaDeRostoMsg>) -> Unit) {
        val gabarito = Gabarito(
            tamanho = pedido.tamanho.toInt(),
            xOlhoDireitoDaPessoa = pedido.xOlhoDireitoDaPessoa,
            xOlhoEsquerdoDaPessoa = pedido.xOlhoEsquerdoDaPessoa,
            yDosOlhos = pedido.yDosOlhos,
        )
        // O limite de 512 evita que um pedido errado aloque centenas de MB.
        if (gabarito.tamanho !in 16..512 ||
            gabarito.xOlhoDireitoDaPessoa >= gabarito.xOlhoEsquerdoDaPessoa
        ) {
            responder(Result.failure(FlutterError("pedido-invalido", "Pedido de recorte inválido.")))
            return
        }
        if (pausado) {
            responder(Result.failure(FlutterError("analise-pausada", "A análise está pausada.")))
            return
        }
        cancelarCaptura("captura-substituida", "Outro pedido de captura chegou.")
        capturaPendente = CapturaPendente(gabarito, responder)
    }

    private fun cancelarCaptura(codigo: String, mensagem: String) {
        val pendente = capturaPendente ?: return
        capturaPendente = null
        pendente.responder(Result.failure(FlutterError(codigo, mensagem)))
    }

    /**
     * Responde a captura pendente com este frame. O Kotlin não decide se a
     * captura serve: ele manda o frame inteiro, e o Dart confere a
     * qualidade, o número de rostos e o ID (a regra fica no `_core`).
     */
    private fun responderCaptura(
        frame: FrameDeRostosMsg,
        rostos: List<Face>,
        imagem: ImageProxy,
        rotacao: Int,
    ) {
        val pendente = capturaPendente ?: return
        capturaPendente = null
        val resposta = try {
            CapturaDeRostoMsg(
                frame = frame,
                rgb = recortar(rostos, imagem, rotacao, pendente.gabarito),
                tamanho = pendente.gabarito.tamanho.toLong(),
            )
        } catch (e: Exception) {
            Log.e(TAG, "Falha no recorte do rosto", e)
            pendente.responder(Result.failure(FlutterError("recorte-falhou", e.message)))
            return
        }
        pendente.responder(Result.success(resposta))
    }

    /**
     * Recorta o rosto principal (o maior, o mesmo `principal` do Dart).
     *
     * Os olhos vêm do **contorno** `FaceContour.LEFT_EYE` e `RIGHT_EYE` (16
     * pontos em volta de cada olho), pelo centro dos pontos. Alternativa
     * descartada: os landmarks `FaceLandmark.LEFT_EYE` e `RIGHT_EYE`. Eles
     * pedem o `LANDMARK_MODE_ALL`, que o ML Kit calcularia em **todo**
     * frame, só para usar 1 vez na captura. O contorno já está ligado
     * (`CONTOUR_MODE_ALL`) para o desenho, e o centro do contorno do olho
     * fica muito perto do landmark.
     *
     * O ML Kit só calcula o contorno do rosto mais proeminente. Com 2 rostos
     * no frame, o maior pode ficar sem olhos: o recorte volta `null`, e o
     * Dart já recusa o frame com 2 rostos de qualquer jeito.
     */
    private fun recortar(
        rostos: List<Face>,
        imagem: ImageProxy,
        rotacao: Int,
        gabarito: Gabarito,
    ): ByteArray? {
        val rosto = rostos.maxByOrNull { it.boundingBox.width() } ?: return null
        val olhoDireito = centro(pontosDoContorno(rosto, FaceContour.RIGHT_EYE)) ?: return null
        val olhoEsquerdo = centro(pontosDoContorno(rosto, FaceContour.LEFT_EYE)) ?: return null
        val planos = imagem.planes
        return recortarRostoAlinhado(
            y = PlanoYuv(planos[0].buffer, planos[0].rowStride, planos[0].pixelStride),
            u = PlanoYuv(planos[1].buffer, planos[1].rowStride, planos[1].pixelStride),
            v = PlanoYuv(planos[2].buffer, planos[2].rowStride, planos[2].pixelStride),
            larguraBruta = imagem.width,
            alturaBruta = imagem.height,
            rotacaoGraus = rotacao,
            alinhamento = alinhamentoPelosOlhos(olhoDireito, olhoEsquerdo, gabarito),
            tamanho = gabarito.tamanho,
        )
    }

    private fun pontosDoContorno(rosto: Face, tipo: Int): List<PontoXY>? =
        rosto.getContour(tipo)?.points?.map { PontoXY(it.x.toDouble(), it.y.toDouble()) }

    private fun montarFrame(
        rostos: List<Face>,
        largura: Int,
        altura: Int,
        rotacao: Int,
        info: InfoDoVinculo,
        luz: Double,
    ): FrameDeRostosMsg {
        val resolucaoPreview = info.resolucaoPreview
        return FrameDeRostosMsg(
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
                    probabilidadeOlhoEsquerdoAberto = rosto.leftEyeOpenProbability?.toDouble(),
                    probabilidadeOlhoDireitoAberto = rosto.rightEyeOpenProbability?.toDouble(),
                    idDeRastreio = rosto.trackingId?.toLong(),
                )
            },
            timestampMs = System.currentTimeMillis(),
            luminanciaMedia = luz,
        )
    }

    fun fechar() {
        cancelarCaptura("analise-fechada", "A câmera foi liberada.")
        detector.close()
    }

    private companion object {
        const val TAG = "AnalisadorDeRostos"
    }
}
