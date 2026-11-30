package com.checkinfacial.checkin_facial_native

import android.content.Context
import androidx.camera.view.PreviewView
import androidx.lifecycle.LifecycleOwner
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding

/**
 * Ponto de entrada do plugin. Liga as 3 partes da ponte:
 *
 * - [PlataformaHostApi] (Pigeon): métodos que o Dart chama, entre eles a
 *   captura do rosto recortado (Fase 4).
 * - [FramesStreamHandler] (Pigeon, EventChannel): resultado da detecção de cada frame.
 * - [CameraPreviewFactory] (PlatformView): o preview da câmera.
 */
class CheckinFacialNativePlugin : FlutterPlugin, ActivityAware, PlataformaHostApi {

    private lateinit var contexto: Context
    private lateinit var analisador: AnalisadorDeRostos
    private lateinit var camera: CameraController
    private lateinit var fabricaDePreview: CameraPreviewFactory
    private val emissor = EmissorDeFrames()
    private val permissao = PermissaoCameraHandler()
    private var activityBinding: ActivityPluginBinding? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        contexto = binding.applicationContext
        analisador = AnalisadorDeRostos(emissor::emitir)
        // O construtor não recebe mais um `CameraSelector`: a lente é um
        // estado do `CameraController` (frontal por padrão neste app).
        camera = CameraController(contexto, analisador, emissor::erro)
        fabricaDePreview = CameraPreviewFactory(camera)
        PlataformaHostApi.setUp(binding.binaryMessenger, this)
        FramesStreamHandler.register(binding.binaryMessenger, emissor)
        binding.platformViewRegistry.registerViewFactory(
            CameraPreviewFactory.VIEW_TYPE,
            fabricaDePreview,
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

    override fun usarLenteFrontal(frontal: Boolean) = camera.usarLenteFrontal(frontal)

    override fun usarModoDeEscala(modo: ModoDeEscalaMsg) {
        fabricaDePreview.scaleType = when (modo) {
            ModoDeEscalaMsg.PREENCHER_CENTRO -> PreviewView.ScaleType.FILL_CENTER
            ModoDeEscalaMsg.AJUSTAR_CENTRO -> PreviewView.ScaleType.FIT_CENTER
        }
    }

    override fun capturarRosto(
        pedido: PedidoDeRecorteMsg,
        callback: (Result<CapturaDeRostoMsg>) -> Unit,
    ) = analisador.capturar(pedido, callback)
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
