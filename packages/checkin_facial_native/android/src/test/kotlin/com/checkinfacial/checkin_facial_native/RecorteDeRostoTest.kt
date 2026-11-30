package com.checkinfacial.checkin_facial_native

import java.nio.ByteBuffer
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class RecorteDeRostoTest {

    private val arcFace = Gabarito(
        tamanho = 112,
        xOlhoDireitoDaPessoa = 38.2946 / 112,
        xOlhoEsquerdoDaPessoa = 73.5318 / 112,
        yDosOlhos = (51.6963 + 51.5014) / 2 / 112,
    )

    /** A conta do `_core` (`pontoBrutoParaEmPe`), para conferir a inversa. */
    private fun brutoParaEmPe(p: PontoXY, rotacao: Int, w: Int, h: Int): PontoXY = when (rotacao) {
        0 -> p
        90 -> PontoXY(h - p.y, p.x)
        180 -> PontoXY(w - p.x, h - p.y)
        270 -> PontoXY(p.y, w - p.x)
        else -> error("rotação")
    }

    private fun perto(esperado: PontoXY, atual: PontoXY) {
        assertEquals(esperado.x, atual.x, 1e-9)
        assertEquals(esperado.y, atual.y, 1e-9)
    }

    /** Plano com 1 byte por pixel e um enchimento no fim de cada linha. */
    private fun plano(largura: Int, altura: Int, pixelStride: Int = 1, valor: (Int, Int) -> Int): PlanoYuv {
        val rowStride = largura * pixelStride + 16
        val buffer = ByteBuffer.allocate(rowStride * altura)
        for (y in 0 until altura) {
            for (x in 0 until largura) {
                buffer.put(y * rowStride + x * pixelStride, valor(x, y).toByte())
            }
        }
        return PlanoYuv(buffer, rowStride, pixelStride)
    }

    /** Alinhamento sem giro e sem escala: o recorte (u, v) lê o ponto (u + dx, v + dy). */
    private fun deslocamento(dx: Double, dy: Double): Alinhamento {
        val s = arcFace.tamanho
        return alinhamentoPelosOlhos(
            PontoXY(arcFace.xOlhoDireitoDaPessoa * s + dx, arcFace.yDosOlhos * s + dy),
            PontoXY(arcFace.xOlhoEsquerdoDaPessoa * s + dx, arcFace.yDosOlhos * s + dy),
            arcFace,
        )
    }

    @Test
    fun `em pe para bruto segue o exemplo do MlKitAnalyzer em 90 graus`() {
        perto(PontoXY(0.0, 960.0), emPeParaBruto(PontoXY(0.0, 0.0), 90, 1280, 960))
    }

    @Test
    fun `em pe para bruto desfaz a conta do core nas 4 rotacoes`() {
        val bruto = PontoXY(100.0, 700.0)
        for (rotacao in listOf(0, 90, 180, 270)) {
            val emPe = brutoParaEmPe(bruto, rotacao, 1280, 960)
            perto(bruto, emPeParaBruto(emPe, rotacao, 1280, 960))
        }
    }

    @Test
    fun `o alinhamento leva os olhos do gabarito aos olhos da imagem`() {
        // Olhos inclinados 20 graus, a 90 px um do outro.
        val angulo = 20 * PI / 180
        val direito = PontoXY(400.0, 500.0)
        val esquerdo = PontoXY(400 + 90 * cos(angulo), 500 + 90 * sin(angulo))
        val alinhamento = alinhamentoPelosOlhos(direito, esquerdo, arcFace)

        perto(direito, alinhamento.paraEmPe(38.2946, arcFace.yDosOlhos * 112))
        perto(esquerdo, alinhamento.paraEmPe(73.5318, arcFace.yDosOlhos * 112))
    }

    @Test
    fun `o giro deixa a linha dos olhos horizontal no recorte`() {
        val angulo = -15 * PI / 180
        val direito = PontoXY(300.0, 400.0)
        val esquerdo = PontoXY(300 + 80 * cos(angulo), 400 + 80 * sin(angulo))
        val alinhamento = alinhamentoPelosOlhos(direito, esquerdo, arcFace)

        // Andar na horizontal do recorte é andar na direção dos olhos na imagem.
        val a = alinhamento.paraEmPe(10.0, 50.0)
        val b = alinhamento.paraEmPe(100.0, 50.0)
        assertEquals(angulo, kotlin.math.atan2(b.y - a.y, b.x - a.x), 1e-9)
    }

    @Test
    fun `cinza uniforme vira RGB igual e fora do buffer fica preto`() {
        val w = 64
        val h = 48
        val y = plano(w, h) { _, _ -> 200 }
        val u = plano(w / 2, h / 2, pixelStride = 2) { _, _ -> 128 }
        val v = plano(w / 2, h / 2, pixelStride = 2) { _, _ -> 128 }

        val dentro = recortarRostoAlinhado(y, u, v, w, h, 0, deslocamento(-40.0, -40.0), 112)
        // O pixel (50, 50) do recorte lê o ponto (10, 10) da imagem.
        val i = (50 * 112 + 50) * 3
        assertEquals(listOf(200, 200, 200), (0..2).map { dentro[i + it].toInt() and 0xFF })
        // O pixel (0, 0) lê (-40, -40): fora do buffer, preto.
        assertEquals(listOf(0, 0, 0), (0..2).map { dentro[it].toInt() and 0xFF })
        assertEquals(112 * 112 * 3, dentro.size)
    }

    @Test
    fun `a cor usa a BT601 de faixa cheia e o pixelStride do plano`() {
        val w = 8
        val h = 8
        val y = plano(w, h) { _, _ -> 128 }
        // U e V intercalados (pixelStride 2), com valores diferentes, para
        // pegar a leitura do byte errado.
        val u = plano(w / 2, h / 2, pixelStride = 2) { _, _ -> 128 }
        val v = plano(w / 2, h / 2, pixelStride = 2) { _, _ -> 200 }

        val rgb = recortarRostoAlinhado(y, u, v, w, h, 0, deslocamento(-50.0, -50.0), 112)
        val i = (52 * 112 + 52) * 3
        assertEquals((128 + 1.402 * 72).roundToInt(), rgb[i].toInt() and 0xFF)
        assertEquals((128 - 0.714136 * 72).roundToInt(), rgb[i + 1].toInt() and 0xFF)
        assertEquals(128, rgb[i + 2].toInt() and 0xFF)
    }

    @Test
    fun `o brilho usa a interpolacao bilinear entre os centros dos pixels`() {
        val w = 200
        val h = 200
        // Gradiente: o pixel bruto x tem Y = x. Entre os centros, a média
        // ponderada dá X - 0,5 no ponto contínuo X.
        val y = plano(w, h) { x, _ -> x }
        val u = plano(w / 2, h / 2) { _, _ -> 128 }
        val v = plano(w / 2, h / 2) { _, _ -> 128 }

        val rgb = recortarRostoAlinhado(y, u, v, w, h, 0, deslocamento(20.25, 30.0), 112)
        for (coluna in listOf(0, 17, 60, 111)) {
            val esperado = (coluna + 0.5 + 20.25 - 0.5).roundToInt()
            assertEquals(esperado, rgb[(10 * 112 + coluna) * 3].toInt() and 0xFF, "coluna $coluna")
        }
    }

    @Test
    fun `em 90 graus o recorte le a coluna bruta pela linha em pe`() {
        // Em 90°, o bruto x é o y em pé. Um gradiente na horizontal do
        // buffer vira um gradiente na vertical da imagem em pé.
        val w = 200
        val h = 150
        val y = plano(w, h) { x, _ -> x }
        val u = plano(w / 2, h / 2) { _, _ -> 128 }
        val v = plano(w / 2, h / 2) { _, _ -> 128 }

        val rgb = recortarRostoAlinhado(y, u, v, w, h, 90, deslocamento(10.0, 40.0), 112)
        val linha0 = rgb[(0 * 112 + 30) * 3].toInt() and 0xFF
        val linha100 = rgb[(100 * 112 + 30) * 3].toInt() and 0xFF
        assertEquals(40, linha0)
        assertEquals(140, linha100)
        // Na mesma linha, as colunas leem o mesmo valor.
        assertEquals(linha0, rgb[(0 * 112 + 90) * 3].toInt() and 0xFF)
    }

    @Test
    fun `centro do contorno e a media dos pontos`() {
        perto(PontoXY(2.0, 3.0), centro(listOf(PontoXY(0.0, 0.0), PontoXY(4.0, 6.0)))!!)
        assertTrue(centro(emptyList()) == null && centro(null) == null)
    }
}
