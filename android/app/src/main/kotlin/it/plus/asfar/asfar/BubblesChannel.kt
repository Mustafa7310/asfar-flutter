package it.plus.asfar.asfar

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * MethodChannel "asfar/bubbles" bridge used by lib/core/bubbles.dart.
 * Dart -> native: sync {notebook, abd, accent}, hasOverlayPermission,
 * requestOverlayPermission, getInitialOpen.
 * Native -> Dart: openNotebook / openAbd on bubble taps while the engine runs.
 */
object BubblesChannel : MethodChannel.MethodCallHandler {
    private const val NAME = "asfar/bubbles"
    private var channel: MethodChannel? = null
    private var activity: Activity? = null
    private var pendingTap: String? = null

    fun register(activity: Activity, engine: FlutterEngine) {
        this.activity = activity
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, NAME)
        ch.setMethodCallHandler(this)
        channel = ch
        TtsChannel.register(activity, engine)
        pendingTap?.let { deliver(it); pendingTap = null }
        // A cold start from a bubble tap is handed to Dart via getInitialOpen.
    }

    fun unregister() {
        TtsChannel.unregister()
        channel = null
        activity = null
    }

    fun onBubbleTap(target: String) {
        if (channel != null) deliver(target) else pendingTap = target
    }

    private fun deliver(target: String) {
        channel?.invokeMethod(if (target == "notebook") "openNotebook" else "openAbd", null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasOverlayPermission" -> {
                val ctx = activity
                result.success(ctx != null && Settings.canDrawOverlays(ctx))
            }
            "requestOverlayPermission" -> {
                val ctx = activity ?: return result.success(null)
                ctx.startActivity(
                    Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + ctx.packageName))
                )
                result.success(null)
            }
            "getInitialOpen" -> {
                val t = activity?.intent?.getStringExtra("asfar_open")
                activity?.intent?.removeExtra("asfar_open")
                result.success(t)
            }
            "sync" -> {
                val ctx = activity ?: return result.success(null)
                val i = Intent(ctx, BubbleOverlayService::class.java).apply {
                    action = "sync"
                    putExtra("notebook", call.argument<Boolean>("notebook") ?: false)
                    putExtra("abd", call.argument<Boolean>("abd") ?: false)
                    putExtra("accent", call.argument<Int>("accent") ?: 0xFFFF5100.toInt())
                    putExtra("onAccent", call.argument<Int>("onAccent") ?: 0xFFFFFFFF.toInt())
                }
                startOverlayService(ctx, i)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun startOverlayService(ctx: Context, i: Intent) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                ctx.startForegroundService(i)
            } else {
                ctx.startService(i)
            }
        } catch (_: Exception) {
            // Background-start restriction: the next sync applies the state.
        }
    }
}
