package com.checkinfacial.checkin_facial_native

import android.content.Context
import android.view.View
import androidx.camera.view.PreviewView
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/** Cria o preview nativo da câmera para o `AndroidView` do Flutter. */
internal class CameraPreviewFactory(
    private val camera: CameraController,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        CameraPreviewPlatformView(context, camera)

    companion object {
        /** Precisa ser igual ao `viewType` usado no Dart (`CameraPreviewNativa`). */
        const val VIEW_TYPE = "checkin_facial_native/camera_preview"
    }
}

/**
 * A câmera liga quando o widget entra na árvore e desliga no `dispose`.
 *
 * `FILL_CENTER` preenche a tela e corta as bordas que sobram. O
 * `ConversorDeCoordenadas` do Dart usa exatamente a mesma regra: se você mudar
 * o `scaleType` aqui, mude a conta lá também.
 */
internal class CameraPreviewPlatformView(
    context: Context,
    private val camera: CameraController,
) : PlatformView {

    private val previewView = PreviewView(context).apply {
        // COMPATIBLE usa TextureView: funciona nos 2 modos de composição do
        // AndroidView (o modo TLHC não desenha SurfaceView).
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        scaleType = PreviewView.ScaleType.FILL_CENTER
    }

    init {
        camera.vincular(previewView)
    }

    override fun getView(): View = previewView

    override fun dispose() = camera.desvincular()
}
