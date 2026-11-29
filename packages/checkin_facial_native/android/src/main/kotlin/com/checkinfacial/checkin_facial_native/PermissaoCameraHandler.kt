package com.checkinfacial.checkin_facial_native

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.PluginRegistry

/** Consulta e pede a permissão de câmera. */
internal class PermissaoCameraHandler : PluginRegistry.RequestPermissionsResultListener {

    var activity: Activity? = null
    private var pedidoPendente: ((Result<StatusPermissaoMsg>) -> Unit)? = null

    fun status(contexto: Context): StatusPermissaoMsg =
        if (concedida(contexto)) StatusPermissaoMsg.CONCEDIDA else StatusPermissaoMsg.NEGADA

    fun solicitar(callback: (Result<StatusPermissaoMsg>) -> Unit) {
        val atual = activity ?: run {
            callback(Result.failure(FlutterError("sem-activity", "O plugin não está ligado a uma Activity.")))
            return
        }
        if (concedida(atual)) {
            callback(Result.success(StatusPermissaoMsg.CONCEDIDA))
            return
        }
        if (pedidoPendente != null) {
            callback(Result.failure(FlutterError("pedido-em-andamento", "Já existe um pedido de permissão aberto.")))
            return
        }
        pedidoPendente = callback
        ActivityCompat.requestPermissions(atual, arrayOf(Manifest.permission.CAMERA), CODIGO_PEDIDO)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != CODIGO_PEDIDO) return false
        val callback = pedidoPendente ?: return true
        pedidoPendente = null

        val status = when {
            grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED -> StatusPermissaoMsg.CONCEDIDA
            // Sem justificativa depois de uma recusa, a recusa é permanente.
            activity?.let {
                ActivityCompat.shouldShowRequestPermissionRationale(it, Manifest.permission.CAMERA)
            } == true -> StatusPermissaoMsg.NEGADA
            else -> StatusPermissaoMsg.NEGADA_PERMANENTEMENTE
        }
        callback(Result.success(status))
        return true
    }

    private fun concedida(contexto: Context) =
        ContextCompat.checkSelfPermission(contexto, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED

    private companion object {
        const val CODIGO_PEDIDO = 0x4C44
    }
}
