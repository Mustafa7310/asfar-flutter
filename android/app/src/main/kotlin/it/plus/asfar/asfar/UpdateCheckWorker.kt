package it.plus.asfar.asfar

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/**
 * Once a day (when online) reads the latest public release of Mustafa7310/asfar-android and,
 * if it is newer than the installed version, posts one local notification per release.
 * Free: no push service, no account. Tapping the notification opens the app, which then shows
 * the update window on first launch (offerUpdateOnLaunch in update_check.dart).
 */
class UpdateCheckWorker(private val ctx: Context, params: WorkerParameters) : Worker(ctx, params) {

    override fun doWork(): Result {
        val tag = latestTag() ?: return Result.retry()
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!isNewer(tag, installedVersion()) || prefs.getString(KEY_NOTIFIED, "") == tag) return Result.success()
        if (!NotificationManagerCompat.from(ctx).areNotificationsEnabled()) return Result.success()
        notifyUpdate()
        prefs.edit().putString(KEY_NOTIFIED, tag).apply()
        return Result.success()
    }

    private fun installedVersion(): String =
        ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName ?: "0.0.0"

    private fun latestTag(): String? {
        var c: HttpURLConnection? = null
        return try {
            c = (URL(API).openConnection() as HttpURLConnection).apply {
                connectTimeout = 12000
                readTimeout = 12000
                setRequestProperty("Accept", "application/vnd.github+json")
            }
            if (c.responseCode != 200) null
            else JSONObject(c.inputStream.bufferedReader().use { it.readText() }).optString("tag_name").ifEmpty { null }
        } catch (_: Exception) {
            null
        } finally {
            c?.disconnect()
        }
    }

    private fun notifyUpdate() {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "التحديثات", NotificationManager.IMPORTANCE_DEFAULT))
        }
        val open = ctx.packageManager.getLaunchIntentForPackage(ctx.packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pi = PendingIntent.getActivity(ctx, 0, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val n = NotificationCompat.Builder(ctx, CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("في نسخة جديدة من أسفار")
            .setContentText("افتح التطبيق وحدّث للنسخة الأحدث.")
            .setContentIntent(pi)
            .setAutoCancel(true)
            .build()
        nm.notify(NOTIF_ID, n)
    }

    companion object {
        private const val API = "https://api.github.com/repos/Mustafa7310/asfar-android/releases/latest"
        private const val PREFS = "asfar_update"
        private const val KEY_NOTIFIED = "notified_tag"
        private const val CHANNEL = "asfar_updates"
        private const val NOTIF_ID = 4107
        private const val WORK_NAME = "asfar_update_check"

        /** Same rule as isNewer() in update_check.dart: compare the first three numbers. */
        internal fun isNewer(tag: String, cur: String): Boolean {
            val a = Regex("\\d+").findAll(tag).map { it.value.toInt() }.toList()
            val b = Regex("\\d+").findAll(cur).map { it.value.toInt() }.toList()
            for (i in 0 until 3) {
                val x = a.getOrElse(i) { 0 }
                val y = b.getOrElse(i) { 0 }
                if (x != y) return x > y
            }
            return false
        }

        /** Daily, only with a network connection; keeps an existing schedule. */
        fun schedule(context: Context) {
            val req = PeriodicWorkRequestBuilder<UpdateCheckWorker>(1, TimeUnit.DAYS)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(WORK_NAME, ExistingPeriodicWorkPolicy.KEEP, req)
        }
    }
}
