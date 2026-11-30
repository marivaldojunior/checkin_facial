package com.checkinfacial.checkin_facial_native

import android.content.Context
import android.view.View
import androidx.camera.view.PreviewView
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/**
 * Cria o preview nativo da câmera para o `AndroidView` do Flutter.
 *
 * A fábrica guarda o [scaleType] atual. O Dart pode mudar o modo antes de o
 * preview existir (o Pigeon e o PlatformView usam canais diferentes), então o
 * preview novo lê o valor guardado aqui.
 */
internal class CameraPreviewFactory(
    private val camera: CameraController,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {

    private var vistaAtual: CameraPreviewPlatformView? = null

    /**
     * `FILL_CENTER` ou `FIT_CENTER`. O `ConversorDeCoordenadas` do Dart
     * precisa usar o mesmo modo: o Dart manda os 2 juntos.
     */
    var scaleType: PreviewView.ScaleType = PreviewView.ScaleType.FILL_CENTER
        set(valor) {
            field = valor
            // O PreviewView recalcula a matriz do preview ao mudar o scaleType.
            vistaAtual?.previewView?.scaleType = valor
        }

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        CameraPreviewPlatformView(context, camera, scaleType) { vista ->
            if (vistaAtual === vista) vistaAtual = null
        }.also { vistaAtual = it }

    companion object {
        /** Precisa ser igual ao `viewType` usado no Dart (`CameraPreviewNativa`). */
        const val VIEW_TYPE = "checkin_facial_native/camera_preview"
    }
}

/**
 * A câmera liga quando o widget entra na árvore e desliga no `dispose`.
 *
 * O `dispose` devolve o número do vínculo: veja `CameraController.desvincular`.
 */
internal class CameraPreviewPlatformView(
    context: Context,
    private val camera: CameraController,
    scaleType: PreviewView.ScaleType,
    private val aoDescartar: (CameraPreviewPlatformView) -> Unit,
) : PlatformView {

    val previewView = PreviewView(context).apply {
        // PERFORMANCE × COMPATIBLE:
        // - PERFORMANCE usa SurfaceView: gasta menos bateria, mas o buffer
        //   não aceita uma matriz livre. A orientação depende de o
        //   targetRotation do Preview ser igual à rotação do display.
        // - COMPATIBLE usa TextureView: aceita qualquer matriz (rotação,
        //   escala e espelho) e funciona nos 2 modos de composição do
        //   AndroidView. O modo TLHC do Flutter não desenha SurfaceView.
        // Fonte: PreviewView.ImplementationMode na referência do CameraX.
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        this.scaleType = scaleType
    }

    private val vinculo = camera.vincular(previewView)

    override fun getView(): View = previewView

    override fun dispose() {
        camera.desvincular(vinculo)
        aoDescartar(this)
    }
}
