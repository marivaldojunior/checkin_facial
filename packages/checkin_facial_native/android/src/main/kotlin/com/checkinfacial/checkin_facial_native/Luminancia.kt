package com.checkinfacial.checkin_facial_native

import androidx.camera.core.ImageProxy
import java.nio.ByteBuffer

/**
 * Passo da amostragem: lê 1 pixel a cada [PASSO_DA_AMOSTRA] colunas e linhas
 * (1 de 64 pixels).
 *
 * Custo por frame: a imagem de análise tem cerca de 1,2 milhão de pixels
 * (1280x960). Ler todos, de 15 a 30 vezes por segundo, ocupa a thread de
 * análise, que também entrega o frame ao ML Kit. Com o passo 8, são cerca de
 * 19 mil leituras. A média é uma medida "de baixa frequência": numa cena
 * real, a diferença para a média completa costuma ficar em poucos níveis
 * (de 255), bem abaixo da folga do limite de luz.
 *
 * Por que não um passo maior: com 16 ou mais, uma grade regular pode cair
 * sempre na mesma faixa de uma textura repetida (uma persiana, por exemplo).
 */
internal const val PASSO_DA_AMOSTRA = 8

/**
 * Luminância média do frame, de 0 (preto) a 255 (branco), pela média do
 * plano Y do formato `YUV_420_888`.
 *
 * O Kotlin só mede. O limite de "pouca luz" fica no Dart
 * (`LimitesDeQualidade` no `_core`), para calibrar sem mexer no nativo.
 *
 * Armadilhas:
 *
 * - O plano 0 do `YUV_420_888` é o Y (o brilho). Não precisa converter para
 *   RGB: o Y já é a luminância.
 * - A câmera aplica a exposição automática antes. Ela puxa a média para o
 *   meio da escala, e a média só cai quando a câmera chega ao limite da
 *   exposição. Por isso o limite no Dart é baixo.
 * - A média é do frame inteiro, não só do rosto. Um rosto escuro na frente
 *   de uma janela clara pode passar. Veja o ADR 0003.
 */
internal fun luminanciaMedia(imagem: ImageProxy): Double {
    val planoY = imagem.planes[0]
    return luminanciaMedia(
        buffer = planoY.buffer,
        largura = imagem.width,
        altura = imagem.height,
        rowStride = planoY.rowStride,
        pixelStride = planoY.pixelStride,
    )
}

/**
 * Versão com os dados crus do plano, separada do `ImageProxy` para ficar
 * fácil de testar na JVM.
 *
 * Por que usar o `rowStride` e o `pixelStride`, e não `y * largura + x`:
 *
 * - `rowStride`: o número de bytes de uma linha no buffer. Muitos aparelhos
 *   alinham cada linha (a 64 bytes, por exemplo) e põem bytes de enchimento
 *   no fim. Com `y * largura`, o índice desliza um pouco a cada linha e a
 *   leitura cai no enchimento ou na linha errada.
 * - `pixelStride`: a distância em bytes entre 2 pixels da mesma linha. A
 *   documentação do Android garante 1 para o plano Y, mas os planos U e V
 *   podem ter 2. Usar o valor do plano custa nada e evita um erro se este
 *   código for copiado para outro plano.
 *
 * Usa o `get(índice)` absoluto: ele não muda a `position` do buffer. O ML
 * Kit lê a mesma imagem depois, e uma `position` alterada pode atrapalhar.
 */
internal fun luminanciaMedia(
    buffer: ByteBuffer,
    largura: Int,
    altura: Int,
    rowStride: Int,
    pixelStride: Int,
    passo: Int = PASSO_DA_AMOSTRA,
): Double {
    var soma = 0L
    var amostras = 0
    var y = 0
    while (y < altura) {
        val inicioDaLinha = y * rowStride
        var x = 0
        while (x < largura) {
            // O `Byte` do Kotlin tem sinal (-128 a 127). O `and 0xFF` lê o
            // valor sem sinal (0 a 255). Sem isso, as áreas claras viram
            // números negativos e a média cai.
            soma += buffer.get(inicioDaLinha + x * pixelStride).toInt() and 0xFF
            amostras++
            x += passo
        }
        y += passo
    }
    return if (amostras == 0) 0.0 else soma.toDouble() / amostras
}
