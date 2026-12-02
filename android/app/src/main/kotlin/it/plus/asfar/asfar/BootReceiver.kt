package it.plus.asfar.asfar

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings

/** Restores the floating bubbles after a device reboot if any was on. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED) return
        val p = context.getSharedPreferences(BubbleOverlayService.PREFS, Context.MODE_PRIVATE)
        if (!p.getBoolean("notebook", false) && !p.getBoolean("abd", false)) return
        if (!Settings.canDrawOverlays(context)) {
            // Permission was revoked: say so; the app shows guidance when opened.
            p.edit().putString("status", "no_overlay").apply()
            return
        }
        val i = Intent(context, BubbleOverlayService::class.java)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(i)
            } else {
                context.startService(i)
            }
        } catch (_: Exception) {
            // Background-start restriction: bubbles return on the next app open.
            p.edit().putString("status", "start_failed").apply()
        }
    }
}
