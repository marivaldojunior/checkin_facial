package com.checkinfacial.checkin_facial_native

import java.nio.ByteBuffer
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.roundToInt
import kotlin.math.sin

/*
 * Recorte e alinhamento do rosto para o modelo de reconhecimento (Fase 4).
 *
 * Roda **só no momento da captura**, e não em todo frame. A detecção e a
 * prova de vida não precisam de pixels RGB: elas usam os números do ML Kit.
 *
 * ## O que acontece com cada pixel do recorte
 *
 * O pedido descreve 5 passos: YUV → RGB, rotação, recorte com margem,
 * alinhamento pelos olhos e redimensionamento. Aqui os 5 viram **uma conta
 * só, feita de trás para a frente**: para cada pixel (u, v) do recorte
 * 112x112, a conta acha o ponto de origem no buffer bruto e lê o YUV
 * daquele ponto.
 *
 * ```text
 *  recorte (u, v) ──semelhança──▶ imagem em pé ──rotação inversa──▶ buffer bruto ──▶ YUV ──▶ RGB
 *                 (escala, giro                (a mesma conta do
 *                  e posição dos olhos)         ConversorDeCoordenadas, ao contrário)
 * ```
 *
 * Custo: 112 x 112 = 12.544 pixels, com 4 leituras de Y e 2 de cor cada. É
 * menos de 2 ms, mesmo na main thread. Alternativas descartadas:
 *
 * - Converter o frame inteiro para RGB (1280 x 960 = 1,2 milhão de pixels)
 *   e depois girar e cortar um `Bitmap` com uma `Matrix`. São 100 vezes mais
 *   pixels convertidos, e o `Bitmap` ARGB do frame ocupa cerca de 4,9 MB.
 * - `ImageProxy.toBitmap()` (CameraX 1.3+). Ele converte em código nativo e
 *   é rápido, mas também cria o `Bitmap` do frame inteiro, e o giro, o corte
 *   e a escala continuam a ser 3 passos com 2 `Bitmap`s no meio.
 *
 * ## Por que o alinhamento melhora o embedding
 *
 * O MobileFaceNet e o ArcFace treinam e testam com rostos alinhados por
 * pontos do rosto (os olhos, o nariz e os cantos da boca) num gabarito fixo
 * de 112 x 112. A rede aprende a comparar rostos **nessa** posição. Um
 * rosto girado ou deslocado fica fora do que a rede viu no treino, e a
 * similaridade da mesma pessoa cai.
 *
 * Fontes:
 * - Chen et al., "MobileFaceNets: Efficient CNNs for Accurate Real-Time Face
 *   Verification on Mobile Devices", CCBR 2018 (arXiv:1804.07573): os rostos
 *   são alinhados com 5 pontos antes do treino e do teste.
 * - Deng et al., "ArcFace", CVPR 2019 (arXiv:1801.07698): "normalised face
 *   crops (112×112)" com 5 pontos do rosto.
 * - O gabarito dos olhos é o `arcface_dst` do InsightFace (vem do Dart).
 *
 * Com 2 pontos (os olhos), a transformação de semelhança define o giro, a
 * escala e a posição. Os 5 pontos do InsightFace ajustam também a altura da
 * boca, mas o ML Kit no modo `FAST` não dá a boca com a mesma precisão, e os
 * olhos já tiram a maior parte do erro (o giro da cabeça para o ombro).
 *
 * Desvio do pedido original: o recorte **não** usa a caixa do ML Kit com uma
 * margem. A caixa do modo `FAST` muda de tamanho entre frames e não marca a
 * escala que o modelo viu no treino. No gabarito, a distância entre os olhos
 * define a escala, e a margem em volta do rosto já vem do próprio gabarito
 * (os olhos ficam a 34% e a 66% da largura e a 46% da altura). Veja o ADR
 * 0005.
 */

/** Ponto em pixels. Não usa o `PointF` do Android, para o teste rodar na JVM. */
internal data class PontoXY(val x: Double, val y: Double)

/** Um plano do `YUV_420_888`, com os passos de linha e de pixel. */
internal class PlanoYuv(val buffer: ByteBuffer, val rowStride: Int, val pixelStride: Int) {
    /** Leitura absoluta: não muda a `position` do buffer (veja `Luminancia.kt`). */
    fun ler(x: Int, y: Int): Int = buffer.get(y * rowStride + x * pixelStride).toInt() and 0xFF
}

/** Onde os olhos ficam no recorte. Vem do Dart (`PedidoDeRecorteMsg`). */
internal class Gabarito(
    val tamanho: Int,
    val xOlhoDireitoDaPessoa: Double,
    val xOlhoEsquerdoDaPessoa: Double,
    val yDosOlhos: Double,
)

/**
 * Transformação de semelhança que leva um ponto do recorte para a imagem em
 * pé (o referencial do ML Kit):
 *
 * ```text
 *  p = olhoDireito + [a  -b] · ((u, v) - destino)
 *                    [b   a]
 *  a = escala · cos(θ),  b = escala · sin(θ)
 * ```
 *
 * `θ` é a inclinação da linha dos olhos na imagem. Ler a imagem com esse
 * giro deixa a linha dos olhos **horizontal** no recorte.
 */
internal class Alinhamento(
    val origem: PontoXY,
    val destino: PontoXY,
    val a: Double,
    val b: Double,
) {
    fun paraEmPe(u: Double, v: Double): PontoXY {
        val du = u - destino.x
        val dv = v - destino.y
        return PontoXY(origem.x + a * du - b * dv, origem.y + b * du + a * dv)
    }
}

/**
 * Monta o [Alinhamento] pelos olhos da pessoa.
 *
 * "Direito" e "esquerdo" são os olhos **da pessoa** (como o ML Kit). Na
 * imagem sem espelho, o olho direito fica à esquerda. O gabarito segue a
 * mesma regra, então o recorte sai sem espelho, igual à análise. Isso vale
 * no cadastro e no check-in, e os 2 embeddings ficam comparáveis.
 *
 * Armadilha: se a imagem viesse espelhada, os olhos trocariam de lado e o
 * giro seria de quase 180° (o rosto de cabeça para baixo). A análise do
 * CameraX nunca é espelhada (veja o ADR 0004), e a qualidade já limita o
 * ângulo Z a 15°.
 */
internal fun alinhamentoPelosOlhos(
    olhoDireitoDaPessoa: PontoXY,
    olhoEsquerdoDaPessoa: PontoXY,
    gabarito: Gabarito,
): Alinhamento {
    val dx = olhoEsquerdoDaPessoa.x - olhoDireitoDaPessoa.x
    val dy = olhoEsquerdoDaPessoa.y - olhoDireitoDaPessoa.y
    val distanciaNoRecorte =
        (gabarito.xOlhoEsquerdoDaPessoa - gabarito.xOlhoDireitoDaPessoa) * gabarito.tamanho
    // Pixels da imagem por pixel do recorte. Com o rosto a 40 cm (cerca de
    // 290 px de largura), a escala fica perto de 2,5: o recorte reduz a
    // imagem.
    val escala = hypot(dx, dy) / distanciaNoRecorte
    val angulo = atan2(dy, dx)
    return Alinhamento(
        origem = olhoDireitoDaPessoa,
        destino = PontoXY(
            gabarito.xOlhoDireitoDaPessoa * gabarito.tamanho,
            gabarito.yDosOlhos * gabarito.tamanho,
        ),
        a = escala * cos(angulo),
        b = escala * sin(angulo),
    )
}

/**
 * Leva um ponto da imagem em pé de volta ao buffer bruto. É a conta
 * inversa de `ConversorDeCoordenadas.pontoBrutoParaEmPe` (no `_core`):
 *
 * - 90°: em pé = (H - by, bx), então bruto = (ey, H - ex);
 * - 180°: em pé = (W - bx, H - by), então bruto = (W - ex, H - ey);
 * - 270°: em pé = (by, W - bx), então bruto = (W - ey, ex).
 *
 * `W` e `H` são a largura e a altura **brutas** do buffer. O teste confere
 * o exemplo do `MlKitAnalyzer`: em 90°, o (0, 0) em pé é o pixel (0, H).
 */
internal fun emPeParaBruto(
    emPe: PontoXY,
    rotacaoGraus: Int,
    larguraBruta: Int,
    alturaBruta: Int,
): PontoXY = when (((rotacaoGraus % 360) + 360) % 360) {
    0 -> emPe
    90 -> PontoXY(emPe.y, alturaBruta - emPe.x)
    180 -> PontoXY(larguraBruta - emPe.x, alturaBruta - emPe.y)
    270 -> PontoXY(larguraBruta - emPe.y, emPe.x)
    else -> throw IllegalArgumentException("rotação inválida: $rotacaoGraus")
}

/**
 * Recorta o rosto alinhado e devolve os bytes RGB crus: `tamanho * tamanho
 * * 3`, linha a linha. Os pontos fora do buffer ficam pretos, como no
 * `cv2.warpAffine` do InsightFace (`borderValue = 0`).
 *
 * Conversão de cor: o `YUV_420_888` guarda o brilho (Y) em todos os pixels
 * e a cor (U e V) em 1 pixel a cada 2 x 2 (4:2:0). A conta usa a BT.601 de
 * faixa cheia, a mesma do JPEG (JFIF, ITU-T T.871):
 *
 * ```text
 *  R = Y + 1,402 (V - 128)
 *  G = Y - 0,344136 (U - 128) - 0,714136 (V - 128)
 *  B = Y + 1,772 (U - 128)
 * ```
 *
 * Armadilhas do YUV:
 * - Os planos U e V costumam ter `pixelStride` 2 (U e V intercalados, como
 *   no NV21). Ler com `x + y * largura` pega o byte da outra cor.
 * - O `rowStride` pode ser maior que a largura (enchimento no fim da linha).
 * - Alguns aparelhos usam a faixa de vídeo (Y de 16 a 235). Com a fórmula
 *   de faixa cheia, a cor fica com um pouco menos de contraste. O efeito no
 *   embedding é pequeno e igual no cadastro e no check-in do mesmo aparelho.
 *
 * O brilho usa a interpolação bilinear (4 vizinhos): o recorte reduz a
 * imagem cerca de 2,5 vezes, e o vizinho mais próximo deixaria serrilhado.
 * A cor usa o vizinho mais próximo: ela já tem metade da resolução, e o
 * olho (e a rede) sentem menos o erro de cor.
 */
internal fun recortarRostoAlinhado(
    y: PlanoYuv,
    u: PlanoYuv,
    v: PlanoYuv,
    larguraBruta: Int,
    alturaBruta: Int,
    rotacaoGraus: Int,
    alinhamento: Alinhamento,
    tamanho: Int,
): ByteArray {
    val saida = ByteArray(tamanho * tamanho * 3)
    val ultimaColunaDeCor = (larguraBruta - 1) / 2
    val ultimaLinhaDeCor = (alturaBruta - 1) / 2
    var indice = 0
    for (linha in 0 until tamanho) {
        for (coluna in 0 until tamanho) {
            // O centro do pixel (+ 0,5), e não o canto: sem isso, o recorte
            // inteiro desliza meio pixel para cima e para a esquerda.
            val emPe = alinhamento.paraEmPe(coluna + 0.5, linha + 0.5)
            val bruto = emPeParaBruto(emPe, rotacaoGraus, larguraBruta, alturaBruta)
            if (bruto.x < 0 || bruto.y < 0 || bruto.x >= larguraBruta || bruto.y >= alturaBruta) {
                indice += 3
                continue
            }
            val luma = bilinear(y, bruto.x, bruto.y, larguraBruta, alturaBruta)
            val cx = minOf(bruto.x.toInt() / 2, ultimaColunaDeCor)
            val cy = minOf(bruto.y.toInt() / 2, ultimaLinhaDeCor)
            val cb = u.ler(cx, cy) - 128.0
            val cr = v.ler(cx, cy) - 128.0
            saida[indice++] = paraByte(luma + 1.402 * cr)
            saida[indice++] = paraByte(luma - 0.344136 * cb - 0.714136 * cr)
            saida[indice++] = paraByte(luma + 1.772 * cb)
        }
    }
    return saida
}

/** Média ponderada dos 4 pixels de Y em volta do ponto (em coordenadas de borda). */
private fun bilinear(plano: PlanoYuv, x: Double, y: Double, largura: Int, altura: Int): Double {
    // O centro do pixel i fica em i + 0,5.
    val fx = x - 0.5
    val fy = y - 0.5
    val x0f = floor(fx)
    val y0f = floor(fy)
    val tx = fx - x0f
    val ty = fy - y0f
    val x0 = x0f.toInt().coerceIn(0, largura - 1)
    val x1 = (x0f.toInt() + 1).coerceIn(0, largura - 1)
    val y0 = y0f.toInt().coerceIn(0, altura - 1)
    val y1 = (y0f.toInt() + 1).coerceIn(0, altura - 1)
    val cima = plano.ler(x0, y0) * (1 - tx) + plano.ler(x1, y0) * tx
    val baixo = plano.ler(x0, y1) * (1 - tx) + plano.ler(x1, y1) * tx
    return cima * (1 - ty) + baixo * ty
}

/** O `Byte` do Kotlin tem sinal: 200 vira -56 no array, e o Dart lê 200 de volta. */
private fun paraByte(valor: Double): Byte = valor.roundToInt().coerceIn(0, 255).toByte()

/** O centro de um contorno (a média dos pontos). `null` sem pontos. */
internal fun centro(pontos: List<PontoXY>?): PontoXY? {
    if (pontos.isNullOrEmpty()) return null
    return PontoXY(pontos.sumOf { it.x } / pontos.size, pontos.sumOf { it.y } / pontos.size)
}
