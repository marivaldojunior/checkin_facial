package com.checkinfacial.checkin_facial_native

import android.content.Context
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.util.Size
import android.view.Display
import android.view.Surface
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Fatos sobre o vínculo que produziu um frame. O analisador copia estes
 * dados para cada frame que envia ao Dart.
 *
 * Por que a lente vai com o frame, e não como um estado global: na troca de
 * lente, o ML Kit ainda termina o frame da câmera antiga (~100 ms) depois do
 * novo vínculo. Se o Dart usasse a lente que ele mesmo pediu, esse frame
 * atrasado sairia com o espelho errado. Cada vínculo cria a sua instância,
 * então o frame sempre carrega a lente que o capturou.
 *
 * No App 3 a lente é sempre a frontal. Mesmo assim, ela vai com o frame: o
 * Dart decide o espelho só com o frame, e a classe continua igual à do App 2.
 */
internal class InfoDoVinculo(val lenteFrontal: Boolean) {
    /**
     * Resolução do stream do Preview, nas coordenadas do sensor (sem
     * rotação). Só existe depois do `bindToLifecycle`.
     */
    @Volatile var resolucaoPreview: Size? = null
}

/**
 * Analisador genérico. É o mesmo papel do `ImageAnalysis.Analyzer`, mais o
 * [InfoDoVinculo] do vínculo que gerou a imagem.
 */
internal fun interface AnalisadorDeCamera {
    /** Precisa fechar a [imagem], senão o CameraX para de entregar frames. */
    fun analisar(imagem: ImageProxy, info: InfoDoVinculo)
}

/**
 * Liga a câmera (preview + análise) ao ciclo de vida da Activity.
 *
 * Esta classe é genérica: o analisador vem de fora. É uma cópia da versão
 * da Fase 2 do App 2 (tradutor_visual), com outro analisador. Mude as 2
 * cópias juntas, para os apps não ficarem diferentes.
 *
 * Decisão importante para o overlay: o preview e a análise usam a **mesma
 * proporção (4:3)**. Assim os 2 streams mostram o mesmo campo de visão, e o
 * Dart leva as caixas e os contornos do ML Kit para a tela com uma conta só
 * (veja o `ConversorDeCoordenadas` no `_core`, o `docs/adr/0004` deste app e
 * o `docs/adr/0002` do tradutor_visual).
 *
 * Rotação: veja [atualizarRotacao]. Lente: veja [usarLenteFrontal].
 */
internal class CameraController(
    private val contexto: Context,
    private val analisador: AnalisadorDeCamera,
    private val aoFalhar: (codigo: String, mensagem: String?) -> Unit,
) {
    /** A Activity atual (a `FlutterActivity` implementa `LifecycleOwner`). */
    var lifecycleOwner: LifecycleOwner? = null

    /**
     * A lente do próximo vínculo. Mude com [usarLenteFrontal].
     *
     * Começa na frontal, ao contrário do App 2: o check-in é uma selfie. O
     * app não tem botão de troca, mas o Dart manda a lente ao abrir a tela.
     * Assim, um hot restart (que zera só o Dart) não deixa os 2 lados
     * diferentes.
     */
    var lenteFrontal: Boolean = true
        private set

    private val executorDeAnalise: ExecutorService = Executors.newSingleThreadExecutor()
    private val displayManager = contexto.getSystemService(DisplayManager::class.java)
    private var cameraProvider: ProcessCameraProvider? = null
    private var preview: Preview? = null
    private var analise: ImageAnalysis? = null
    private var previewView: PreviewView? = null

    /**
     * Número do vínculo do preview que está na tela. O preview recebe este
     * número em [vincular] e o devolve em [desvincular].
     */
    private var vinculoAtual = 0

    /**
     * Número de cada abertura da câmera. Se a câmera fecha antes de o
     * `ProcessCameraProvider` ficar pronto, a abertura atrasada é ignorada.
     * É separado de [vinculoAtual] porque a troca de lente abre a câmera de
     * novo sem trocar o preview.
     */
    private var abertura = 0

    /**
     * Por que `DisplayListener`, e não `OrientationEventListener`:
     *
     * - O overlay do Flutter é desenhado no referencial do **display**. A
     *   rotação certa para a conta é a do display, não a do aparelho.
     * - O `OrientationEventListener` (ou o `RotationProvider` do
     *   `camera-view`) segue o acelerômetro. Ele muda antes de o display
     *   girar, e muda mesmo com a rotação automática desligada. Nos 2 casos,
     *   o frame chega girado em relação à tela. Ele serve para apps que
     *   travam a tela em retrato e querem a foto (EXIF) na orientação física.
     * - A `FlutterActivity` declara `configChanges="orientation|..."`: a
     *   Activity não é recriada ao girar, então os use cases mantêm o
     *   `targetRotation` antigo se ninguém o atualizar.
     * - O giro de 180° (paisagem → paisagem invertida) não gera
     *   `onConfigurationChanged`, porque o tamanho da tela não muda. O
     *   `DisplayListener` recebe esse giro.
     *
     * Fonte: https://developer.android.com/media/camera/camerax/orientation-rotation
     */
    private val ouvinteDoDisplay = object : DisplayManager.DisplayListener {
        override fun onDisplayAdded(displayId: Int) = Unit

        override fun onDisplayRemoved(displayId: Int) = Unit

        override fun onDisplayChanged(displayId: Int) {
            if (displayId == idDoDisplay()) atualizarRotacao()
        }
    }

    /**
     * Liga a câmera ao [previewView] e devolve o número deste vínculo. O
     * preview passa esse número para [desvincular].
     */
    fun vincular(previewView: PreviewView): Int {
        val vinculo = ++vinculoAtual
        if (this.previewView == null) {
            displayManager.registerDisplayListener(ouvinteDoDisplay, Handler(Looper.getMainLooper()))
        }
        this.previewView = previewView
        abrir()
        return vinculo
    }

    /**
     * Desliga a câmera só se [vinculo] ainda é o vínculo atual.
     *
     * Armadilha da navegação: ao abrir uma tela com preview por cima de outra
     * (ou ao trocar uma pela outra), o preview novo vincula **antes** de o
     * antigo receber o `dispose`. Sem o número do vínculo, o `dispose`
     * atrasado do preview antigo desligaria a câmera do preview novo.
     */
    fun desvincular(vinculo: Int) {
        if (vinculo != vinculoAtual || previewView == null) return
        displayManager.unregisterDisplayListener(ouvinteDoDisplay)
        previewView = null
        fechar()
    }

    /**
     * Troca a lente. Se um preview está na tela, a câmera abre de novo com a
     * lente nova. O CameraX não troca a lente de um vínculo existente: é
     * preciso fazer `unbind` e `bindToLifecycle` com outro `CameraSelector`.
     */
    fun usarLenteFrontal(frontal: Boolean) {
        if (frontal == lenteFrontal) return
        lenteFrontal = frontal
        if (previewView != null) abrir()
    }

    fun liberar() {
        if (previewView != null) displayManager.unregisterDisplayListener(ouvinteDoDisplay)
        previewView = null
        fechar()
        executorDeAnalise.shutdown()
    }

    private fun abrir() {
        val view = previewView ?: return
        val owner = lifecycleOwner ?: run {
            aoFalhar("sem-activity", "O plugin não está ligado a uma Activity.")
            return
        }
        val minhaAbertura = ++abertura
        val frontal = lenteFrontal
        val futuro = ProcessCameraProvider.getInstance(contexto)
        futuro.addListener({
            if (minhaAbertura != abertura) return@addListener
            try {
                val provider = futuro.get()
                cameraProvider = provider
                val seletor = if (frontal) {
                    CameraSelector.DEFAULT_FRONT_CAMERA
                } else {
                    CameraSelector.DEFAULT_BACK_CAMERA
                }
                if (!provider.hasCamera(seletor)) {
                    aoFalhar("lente-indisponivel", "O aparelho não tem a câmera pedida.")
                    return@addListener
                }
                val info = InfoDoVinculo(frontal)
                val rotacao = rotacaoDoDisplay()
                val novoPreview = criarPreview(view, rotacao)
                val novaAnalise = criarAnalise(rotacao, info)
                provider.unbindAll()
                provider.bindToLifecycle(owner, seletor, novoPreview, novaAnalise)
                info.resolucaoPreview = novoPreview.resolutionInfo?.resolution
                preview = novoPreview
                analise = novaAnalise
            } catch (e: Exception) {
                Log.e(TAG, "Falha ao abrir a câmera", e)
                aoFalhar("camera-indisponivel", e.message)
            }
        }, ContextCompat.getMainExecutor(contexto))
    }

    private fun fechar() {
        abertura++
        cameraProvider?.unbindAll()
        preview = null
        analise = null
    }

    /**
     * Atualiza o `targetRotation` dos 2 use cases para a rotação atual do
     * display.
     *
     * Armadilha: `targetRotation` e `rotationDegrees` são coisas diferentes.
     * - `targetRotation` é uma constante `Surface.ROTATION_0/90/180/270`
     *   (valores 0, 1, 2, 3, não graus). Ela diz em que orientação o display
     *   está.
     * - `ImageInfo.rotationDegrees` está em graus. É a rotação, no sentido
     *   horário, que deixa o buffer "em pé" para esse `targetRotation`. O
     *   CameraX calcula: traseira = (sensor − display + 360) % 360;
     *   frontal = (sensor + display) % 360.
     *
     * Exemplo com o sensor a 90° (o mais comum na câmera traseira): em pé,
     * 90; paisagem (`ROTATION_90`), 0; paisagem invertida, 180. A frontal
     * deste app costuma ter o sensor a 270°: em pé, 270; paisagem, 0;
     * paisagem invertida, 180.
     *
     * O buffer do sensor **não gira**: o CameraX só muda o número
     * `rotationDegrees` de cada frame. O Kotlin envia esse número e o tamanho
     * bruto ao Dart, e o Dart faz a conta.
     */
    private fun atualizarRotacao() {
        val rotacao = rotacaoDoDisplay()
        // No COMPATIBLE (TextureView), o PreviewView corrige o giro sozinho
        // com uma matriz. Mesmo assim o Preview recebe a rotação nova: no
        // PERFORMANCE (SurfaceView) não existe essa correção, e a imagem
        // fica girada se o targetRotation não for igual ao do display.
        preview?.targetRotation = rotacao
        analise?.targetRotation = rotacao
    }

    /**
     * Usa o display do [previewView] quando ele já está na janela. Antes
     * disso (`display` é nulo logo após o `create` do PlatformView), usa o
     * display padrão, que é o mesmo nos celulares.
     */
    private fun idDoDisplay(): Int = previewView?.display?.displayId ?: Display.DEFAULT_DISPLAY

    private fun rotacaoDoDisplay(): Int =
        displayManager.getDisplay(idDoDisplay())?.rotation ?: Surface.ROTATION_0

    private fun criarPreview(previewView: PreviewView, rotacao: Int): Preview =
        Preview.Builder()
            .setResolutionSelector(
                ResolutionSelector.Builder().setAspectRatioStrategy(PROPORCAO_4_3).build(),
            )
            .setTargetRotation(rotacao)
            .build()
            .also { it.setSurfaceProvider(previewView.surfaceProvider) }

    /**
     * 1280x960 (4:3) dá detalhe suficiente para o contorno do rosto sem pesar
     * demais. A `fracaoMinimaDoRosto` do `_core` parte desta resolução. O ML
     * Kit é o gargalo: com `KEEP_ONLY_LATEST`, a câmera descarta os frames
     * que chegam enquanto o ML Kit ainda processa o anterior.
     *
     * Sem `ViewPort`/`UseCaseGroup`, o `cropRect` do frame é a imagem inteira.
     * Isso é proposital: o ML Kit ignora o `cropRect` (veja o ADR 0002).
     */
    private fun criarAnalise(rotacao: Int, info: InfoDoVinculo): ImageAnalysis {
        val resolucao = ResolutionSelector.Builder()
            .setAspectRatioStrategy(PROPORCAO_4_3)
            .setResolutionStrategy(
                ResolutionStrategy(
                    Size(1280, 960),
                    ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                ),
            )
            .build()
        return ImageAnalysis.Builder()
            .setResolutionSelector(resolucao)
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .setTargetRotation(rotacao)
            .build()
            .also { uso ->
                uso.setAnalyzer(executorDeAnalise) { imagem -> analisador.analisar(imagem, info) }
            }
    }

    private companion object {
        const val TAG = "CameraController"
        val PROPORCAO_4_3: AspectRatioStrategy = AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY
    }
}
