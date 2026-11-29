package com.checkinfacial.checkin_facial_native

import android.content.Context
import androidx.camera.core.CameraSelector
import androidx.lifecycle.LifecycleOwner
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding

/**
 * Ponto de entrada do plugin. Liga as 3 partes da ponte:
 *
 * - [PlataformaHostApi] (Pigeon): métodos que o Dart chama.
 * - [FramesStreamHandler] (Pigeon, EventChannel): resultado da detecção de cada frame.
 * - [CameraPreviewFactory] (PlatformView): o preview da câmera.
 */
class CheckinFacialNativePlugin : FlutterPlugin, ActivityAware, PlataformaHostApi {

    private lateinit var contexto: Context
    private lateinit var analisador: AnalisadorDeRostos
    private lateinit var camera: CameraController
    private val emissor = EmissorDeFrames()
    private val permissao = PermissaoCameraHandler()
    private var activityBinding: ActivityPluginBinding? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        contexto = binding.applicationContext
        analisador = AnalisadorDeRostos(emissor::emitir)
        camera = CameraController(
            contexto,
            analisador,
            CameraSelector.DEFAULT_FRONT_CAMERA,
            emissor::erro,
        )
        PlataformaHostApi.setUp(binding.binaryMessenger, this)
        FramesStreamHandler.register(binding.binaryMessenger, emissor)
        binding.platformViewRegistry.registerViewFactory(
            CameraPreviewFactory.VIEW_TYPE,
            CameraPreviewFactory(camera),
        )
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        PlataformaHostApi.setUp(binding.binaryMessenger, null)
        camera.liberar()
        analisador.fechar()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        permissao.activity = binding.activity
        binding.addRequestPermissionsResultListener(permissao)
        camera.lifecycleOwner = binding.activity as? LifecycleOwner
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeRequestPermissionsResultListener(permissao)
        activityBinding = null
        permissao.activity = null
        camera.lifecycleOwner = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun statusPermissaoCamera(): StatusPermissaoMsg = permissao.status(contexto)

    override fun solicitarPermissaoCamera(callback: (Result<StatusPermissaoMsg>) -> Unit) =
        permissao.solicitar(callback)

    override fun pausarAnalise() {
        analisador.pausado = true
    }

    override fun retomarAnalise() {
        analisador.pausado = false
    }
}

/** Guarda o sink do EventChannel enquanto o Dart escuta os frames. */
internal class EmissorDeFrames : FramesStreamHandler() {
    private var sink: PigeonEventSink<FrameDeRostosMsg>? = null

    override fun onListen(p0: Any?, sink: PigeonEventSink<FrameDeRostosMsg>) {
        this.sink = sink
    }

    override fun onCancel(p0: Any?) {
        sink = null
    }

    /** Os listeners do ML Kit rodam na main thread, a mesma do EventChannel. */
    fun emitir(frame: FrameDeRostosMsg) {
        sink?.success(frame)
    }

    fun erro(codigo: String, mensagem: String?) {
        sink?.error(codigo, mensagem, null)
    }
}
