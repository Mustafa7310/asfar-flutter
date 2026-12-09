package it.plus.asfar.asfar

import android.app.Activity
import android.app.AppOpsManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Process
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * MethodChannel "asfar/bubbles" bridge used by lib/core/bubbles.dart.
 * Dart -> native: sync {notebook, abd, accent, onAccent} (returns a status
 * string), status, hasOverlayPermission, requestOverlayPermission,
 * isMiui, miuiBackgroundPopup, openOemSettings, getInitialOpen.
 * Native -> Dart: openNotebook / openAbd on bubble taps while the engine
 * runs, windowClosed when the floating window closes.
 *
 * sync / status results: "started" (service launched), "ok", "no_overlay"
 * (display-over-other-apps permission missing), "add_failed" (the system
 * refused to add the bubble), "start_failed" (service could not start).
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
        pendingTap?.let { deliver(it); pendingTap = null }
        // A cold start from a bubble tap is handed to Dart via getInitialOpen.
    }

    fun unregister() {
        channel = null
        activity = null
    }

    fun onBubbleTap(target: String) {
        if (channel != null) deliver(target) else pendingTap = target
    }

    /** The floating window closed: the main isolate re-reads shared prefs. */
    fun onWindowClosed() {
        channel?.invokeMethod("windowClosed", null)
    }

    private fun deliver(target: String) {
        channel?.invokeMethod(if (target == "notebook") "openNotebook" else "openAbd", null)
    }

    private fun isMiui(): Boolean {
        val m = Build.MANUFACTURER.lowercase()
        return m.contains("xiaomi") || m.contains("redmi") || m.contains("poco")
    }

    /** MIUI "Display pop-up windows while running in the background" (app-op
     *  10021). Without it a bubble is hidden as soon as the app is left. */
    private fun miuiBackgroundPopup(ctx: Context): String {
        if (!isMiui()) return "unknown"
        return try {
            val ops = ctx.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
            val m = AppOpsManager::class.java.getMethod(
                "checkOpNoThrow", Int::class.javaPrimitiveType, Int::class.javaPrimitiveType, String::class.java,
            )
            val r = m.invoke(ops, 10021, Process.myUid(), ctx.packageName) as Int
            if (r == AppOpsManager.MODE_ALLOWED) "allowed" else "denied"
        } catch (_: Exception) {
            "unknown"
        }
    }

    private fun openOemSettings(ctx: Context) {
        if (isMiui()) {
            val i = Intent("miui.intent.action.APP_PERM_EDITOR").apply {
                setClassName("com.miui.securitycenter", "com.miui.permcenter.permissions.PermissionsEditorActivity")
                putExtra("extra_pkgname", ctx.packageName)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            try { ctx.startActivity(i); return } catch (_: Exception) {}
            try {
                ctx.startActivity(
                    Intent("miui.intent.action.APP_PERM_EDITOR").apply {
                        setPackage("com.miui.securitycenter")
                        putExtra("extra_pkgname", ctx.packageName)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                )
                return
            } catch (_: Exception) {}
        }
        try {
            ctx.startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + ctx.packageName))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        } catch (_: Exception) {}
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "hasOverlayPermission" -> {
                val ctx = activity
                result.success(ctx != null && Settings.canDrawOverlays(ctx))
            }
            "requestOverlayPermission" -> {
                val ctx = activity ?: return result.success(null)
                try {
                    ctx.startActivity(
                        Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + ctx.packageName))
                    )
                } catch (_: Exception) {
                    openOemSettings(ctx)
                }
                result.success(null)
            }
            "abdHidden" -> {
                // The Abd section is open inside the app: hide (or restore) the Abd bubble.
                val ctx = activity ?: return result.success(null)
                val hidden = call.argument<Boolean>("hidden") ?: false
                val on = ctx.getSharedPreferences(BubbleOverlayService.PREFS, Context.MODE_PRIVATE).getBoolean("abd", false)
                if (on) {
                    try {
                        ctx.startService(Intent(ctx, BubbleOverlayService::class.java).apply {
                            action = "abd_hidden"; putExtra("hidden", hidden)
                        })
                    } catch (_: Exception) {}
                }
                result.success(null)
            }
            "isMiui" -> result.success(isMiui())
            "miuiBackgroundPopup" -> {
                val ctx = activity ?: return result.success("unknown")
                result.success(miuiBackgroundPopup(ctx))
            }
            "openOemSettings" -> {
                val ctx = activity ?: return result.success(null)
                openOemSettings(ctx)
                result.success(null)
            }
            "status" -> {
                val ctx = activity ?: return result.success("ok")
                result.success(
                    ctx.getSharedPreferences(BubbleOverlayService.PREFS, Context.MODE_PRIVATE)
                        .getString("status", "ok")
                )
            }
            "getInitialOpen" -> {
                val t = activity?.intent?.getStringExtra("asfar_open")
                activity?.intent?.removeExtra("asfar_open")
                result.success(t)
            }
            "sync" -> {
                val ctx = activity ?: return result.success("start_failed")
                val nb = call.argument<Boolean>("notebook") ?: false
                val abd = call.argument<Boolean>("abd") ?: false
                if ((nb || abd) && !Settings.canDrawOverlays(ctx)) {
                    result.success("no_overlay")
                    return
                }
                val i = Intent(ctx, BubbleOverlayService::class.java).apply {
                    action = "sync"
                    putExtra("notebook", nb)
                    putExtra("abd", abd)
                    putExtra("accent", call.argument<Number>("accent")?.toInt() ?: 0xFFFF5100.toInt())
                    putExtra("onAccent", call.argument<Number>("onAccent")?.toInt() ?: 0xFFFFFFFF.toInt())
                    putExtra("bg", call.argument<Number>("bg")?.toInt() ?: 0xFF000000.toInt())
                }
                // Turning everything off must not start a foreground service
                // just to stop it again.
                if (!nb && !abd) {
                    ctx.stopService(Intent(ctx, BubbleOverlayService::class.java))
                    ctx.getSharedPreferences(BubbleOverlayService.PREFS, Context.MODE_PRIVATE).edit()
                        .putBoolean("notebook", false).putBoolean("abd", false)
                        .putInt("accent", i.getIntExtra("accent", 0xFFFF5100.toInt()))
                        .putInt("on_accent", i.getIntExtra("onAccent", 0xFFFFFFFF.toInt()))
                        .putString("status", "ok").apply()
                    result.success("ok")
                    return
                }
                result.success(if (startOverlayService(ctx, i)) "started" else "start_failed")
            }
            else -> result.notImplemented()
        }
    }

    private fun startOverlayService(ctx: Context, i: Intent): Boolean =
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                ctx.startForegroundService(i)
            } else {
                ctx.startService(i)
            }
            true
        } catch (_: Exception) {
            false // Background-start restriction: the next sync applies the state.
        }
}
