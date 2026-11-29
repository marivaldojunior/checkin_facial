package com.checkinfacial.checkin_facial_native

import android.content.Context
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding

/**
 * Ponto de entrada do plugin. Na Fase 0, a ponte só consulta e pede a
 * permissão de câmera. As próximas fases adicionam CameraX e ML Kit.
 */
class CheckinFacialNativePlugin : FlutterPlugin, ActivityAware, PlataformaHostApi {

    private lateinit var contexto: Context
    private val permissao = PermissaoCameraHandler()
    private var activityBinding: ActivityPluginBinding? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        contexto = binding.applicationContext
        PlataformaHostApi.setUp(binding.binaryMessenger, this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        PlataformaHostApi.setUp(binding.binaryMessenger, null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        permissao.activity = binding.activity
        binding.addRequestPermissionsResultListener(permissao)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeRequestPermissionsResultListener(permissao)
        activityBinding = null
        permissao.activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun statusPermissaoCamera(): StatusPermissaoMsg = permissao.status(contexto)

    override fun solicitarPermissaoCamera(callback: (Result<StatusPermissaoMsg>) -> Unit) =
        permissao.solicitar(callback)
}
