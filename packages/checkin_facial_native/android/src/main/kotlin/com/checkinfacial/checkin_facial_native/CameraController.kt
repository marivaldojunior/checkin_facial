package com.checkinfacial.checkin_facial_native

import android.content.Context
import android.util.Log
import android.util.Size
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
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
 * Liga a câmera (preview + análise) ao ciclo de vida da Activity.
 *
 * Esta classe é genérica: o analisador e a câmera (traseira ou frontal) vêm de
 * fora. Esta é uma cópia da versão do App 2 (tradutor_visual). Aqui a câmera é a frontal.
 *
 * Decisão importante para o overlay: o preview e a análise usam a **mesma
 * proporção (4:3)**. O Dart desenha as caixas do ML Kit sobre o preview com
 * uma conta de escala simples (veja `ConversorDeCoordenadas` no `_core`).
 * Essa conta só funciona se as 2 imagens mostram o mesmo campo de visão.
 * Com proporções diferentes (por exemplo, preview 16:9 e análise 4:3), as
 * caixas ficam deslocadas. A Fase 2 estuda o `ViewPort` + `UseCaseGroup` do
 * CameraX, que resolve o mesmo problema de forma geral.
 */
internal class CameraController(
    private val contexto: Context,
    private val analisador: ImageAnalysis.Analyzer,
    private val camera: CameraSelector,
    private val aoFalhar: (codigo: String, mensagem: String?) -> Unit,
) {
    /** A Activity atual (a `FlutterActivity` implementa `LifecycleOwner`). */
    var lifecycleOwner: LifecycleOwner? = null

    private val executorDeAnalise: ExecutorService = Executors.newSingleThreadExecutor()
    private var cameraProvider: ProcessCameraProvider? = null
    private var cameraAtual: Camera? = null

    /**
     * Cada vínculo recebe um número. Se o preview sair da tela antes de o
     * `ProcessCameraProvider` ficar pronto, o vínculo atrasado é ignorado.
     */
    private var geracao = 0

    fun vincular(previewView: PreviewView) {
        val owner = lifecycleOwner ?: run {
            aoFalhar("sem-activity", "O plugin não está ligado a uma Activity.")
            return
        }
        val minhaGeracao = ++geracao
        val futuro = ProcessCameraProvider.getInstance(contexto)
        futuro.addListener({
            if (minhaGeracao != geracao) return@addListener
            try {
                val provider = futuro.get()
                cameraProvider = provider
                provider.unbindAll()
                cameraAtual = provider.bindToLifecycle(
                    owner,
                    camera,
                    criarPreview(previewView),
                    criarAnalise(),
                )
            } catch (e: Exception) {
                Log.e(TAG, "Falha ao abrir a câmera", e)
                aoFalhar("camera-indisponivel", e.message)
            }
        }, ContextCompat.getMainExecutor(contexto))
    }

    fun desvincular() {
        geracao++
        cameraProvider?.unbindAll()
        cameraAtual = null
    }

    fun liberar() {
        desvincular()
        executorDeAnalise.shutdown()
    }

    private fun criarPreview(previewView: PreviewView): Preview =
        Preview.Builder()
            .setResolutionSelector(
                ResolutionSelector.Builder().setAspectRatioStrategy(PROPORCAO_4_3).build(),
            )
            .build()
            .also { it.setSurfaceProvider(previewView.surfaceProvider) }

    /**
     * 1280x960 (4:3) dá detalhe suficiente sem pesar demais. O ML Kit é o
     * gargalo: com `KEEP_ONLY_LATEST`, a câmera descarta os frames que chegam
     * enquanto o ML Kit ainda processa o anterior.
     */
    private fun criarAnalise(): ImageAnalysis {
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
            .build()
            .also { it.setAnalyzer(executorDeAnalise, analisador) }
    }

    private companion object {
        const val TAG = "CameraController"
        val PROPORCAO_4_3: AspectRatioStrategy = AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY
    }
}
