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
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.TimeUnit

/**
 * الفحص الدوري لإشعارات المكتبة والتطبيق في الخلفية، بلا خادم وبلا خدمة دفع.
 *
 * يقرأ نفس ملف notifications.json الذي يقرأه التطبيق، وينشر في نفس قناة «أخبار المكتبة»
 * وبنفس معرّف الإشعار (hashCode للرمز) فيستبدل إشعار Dart ولا يتكرر معه، ويحترم نفس
 * قواعد منع التكرار وساعات الهدوء (٢٢:٠٠–٠٨:٠٠) وسقف ثلاثة إشعارات في اليوم.
 *
 * الحالة مشتركة مع Dart عبر ملف SharedPreferences نفسه الذي يستعمله shared_preferences
 * (اسم الملف FlutterSharedPreferences ومفاتيحه تبدأ بـflutter.)، فلا يعمل الفحص في
 * الخلفية على حساب منع التكرار داخل التطبيق.
 */
class NoticesWorker(private val ctx: Context, params: WorkerParameters) : Worker(ctx, params) {

    override fun doWork(): Result {
        val p = ctx.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()

        // أول تشغيل: ما قبل اليوم لا يُشعر به، فلا يصل المستخدمَ تاريخٌ قديم.
        if (!p.contains(K_SINCE)) {
            p.edit().putLong(K_SINCE, now).apply()
            return Result.success()
        }
        val since = p.getLong(K_SINCE, now)
        val seen = readSeen(p)
        val items = fetch() ?: return Result.retry()

        val fresh = ArrayList<Notice>()
        for (n in items) {
            if (seen.contains(n.id)) continue
            val t = n.time
            if (t != null && t < since) { seen.add(n.id); continue }
            fresh.add(n)
        }
        if (fresh.isEmpty()) {
            writeSeen(p, seen)
            return Result.success()
        }

        // وقت الهدوء: تبقى جديدة حتى ينتهي، بلا استهلاك من سقف اليوم.
        val hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY)
        if (hour >= 22 || hour < 8) return Result.success()
        if (!NotificationManagerCompat.from(ctx).areNotificationsEnabled()) return Result.success()

        val day = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = TimeZone.getDefault() }.format(Date())
        val dayKey = "$K_DAY$day"
        val today = p.getLong(dayKey, 0L)
        var room = PER_DAY - today
        if (room <= 0) return Result.success()

        ensureChannel()
        var sent = 0L
        for (n in fresh) {
            if (room <= 0) break
            post(n)
            seen.add(n.id)
            sent++
            room--
        }
        writeSeen(p, seen)
        p.edit().putLong(dayKey, today + sent).apply()
        return Result.success()
    }

    private class Notice(val id: String, val title: String, val body: String, val time: Long?)

    private fun fetch(): List<Notice>? {
        var c: HttpURLConnection? = null
        return try {
            c = (URL(FEED).openConnection() as HttpURLConnection).apply {
                connectTimeout = 15000
                readTimeout = 15000
                setRequestProperty("Accept", "application/json")
                setRequestProperty("Cache-Control", "no-cache")
            }
            if (c.responseCode != 200) return null
            val raw = c.inputStream.bufferedReader().use { it.readText() }
            parse(raw)
        } catch (_: Exception) {
            null
        } finally {
            c?.disconnect()
        }
    }

    /** نفس قراءة NotificationsFeed.parse في Dart: نفس الحقول ونفس معرّف الاحتياط. */
    private fun parse(raw: String): List<Notice> {
        val head = raw.trimStart()
        val list: JSONArray = if (head.startsWith("[")) {
            JSONArray(raw)
        } else {
            val root = JSONObject(raw)
            (root.opt("notifications") ?: root.opt("items") ?: root.opt("entries")) as? JSONArray ?: JSONArray()
        }
        val out = ArrayList<Notice>()
        for (i in 0 until list.length()) {
            val e = list.optJSONObject(i) ?: continue
            val title = e.optString("title").trim()
            if (title.isEmpty()) continue
            val kind = e.optString("type").ifEmpty { e.optString("kind") }.ifEmpty { "library" }.trim()
            val date = e.optString("date").ifEmpty { e.optString("at") }.ifEmpty { e.optString("published_at") }.trim()
            val id = e.optString("id").trim().ifEmpty { "$kind|$date|$title" }
            val body = e.optString("body").ifEmpty { e.optString("summary") }.ifEmpty { e.optString("text") }.trim()
            out.add(Notice(id, title, body.ifEmpty { title }, parseDate(date)))
        }
        return out
    }

    private fun parseDate(s: String): Long? {
        if (s.isEmpty()) return null
        for (pat in PATTERNS) {
            try {
                val f = SimpleDateFormat(pat, Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
                return f.parse(s)?.time
            } catch (_: Exception) {
                // جرّب النمط التالي
            }
        }
        return null
    }

    /** نفس القناة التي ينشئها Dart: «أخبار المكتبة» library_news، فيستطيع المستخدم إسكاتها وحدها. */
    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL) != null) return
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL, "أخبار المكتبة", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "إشعارات ما أُضيف أو عُدّل في المكتبة وتحديثات التطبيق"
            }
        )
    }

    private fun post(n: Notice) {
        val open = PendingIntent.getActivity(
            ctx, 0,
            Intent(ctx, MainActivity::class.java).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notif = NotificationCompat.Builder(ctx, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setLargeIcon(android.graphics.BitmapFactory.decodeResource(ctx.resources, R.mipmap.ic_launcher))
            .setContentTitle(n.title)
            .setContentText(n.body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(n.body))
            .setSubText("أسفار")
            .setColor(0xFFFF5100.toInt())
            .setCategory(NotificationCompat.CATEGORY_RECOMMENDATION)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        try {
            // نفس معرّف Dart (hashCode & 0x7fffffff): الإشعار نفسه يستبدل ولا يتضاعف.
            NotificationManagerCompat.from(ctx).notify(n.id.hashCode() and 0x7fffffff, notif)
        } catch (_: SecurityException) {
            // إذن الإشعارات مسحوب: لا شيء.
        }
    }

    /**
     * قراءة معرّفات «ما رُئي» بلا انفجار نوعي: shared_preferences في هذه النسخة تحفظ
     * List<String> نصًّا (JSON) لا Set، وgetStringSet على مفتاح نصّي يرمي ClassCastException
     * فتفشل العامل في كل تشغيل: java.lang.String cannot be cast to java.util.Set.
     */
    private fun readSeen(p: android.content.SharedPreferences): MutableSet<String> {
        try {
            val set = p.getStringSet(K_SEEN, null)
            if (set != null) return HashSet(set)
        } catch (_: ClassCastException) {
            // المخزَّن نصّ لا Set: يُقرأ نصًّا أدناه.
        }
        val raw = try {
            p.getString(K_SEEN, null)
        } catch (_: ClassCastException) {
            null
        }
        if (raw.isNullOrEmpty()) return HashSet()
        return try {
            val arr = JSONArray(raw)
            val out = HashSet<String>()
            for (i in 0 until arr.length()) {
                val v = arr.optString(i)
                if (v.isNotEmpty()) out.add(v)
            }
            out
        } catch (_: Exception) {
            HashSet()
        }
    }

    /**
     * الكتابة بنفس نوع القيمة الموجودة: Set إن كان المخزَّن Set، ونصّ JSON إن كان نصًّا
     * (وهو شكل ما تكتبه Dart)، فلا يصطدم التطبيق بنوع مختلف عند القراءة. المفتاح الغائب
     * يُكتب نصًّا لأنه الشكل الذي تكتبه Dart.
     */
    private fun writeSeen(p: android.content.SharedPreferences, values: Set<String>) {
        val isSet = try {
            p.getStringSet(K_SEEN, null) != null
        } catch (_: ClassCastException) {
            false
        }
        if (isSet) p.edit().putStringSet(K_SEEN, values).apply()
        else p.edit().putString(K_SEEN, JSONArray(values.toList()).toString()).apply()
    }

    companion object {
        const val WORK_NAME = "asfar_notices_periodic"
        private const val WORK_FIRST = "asfar_notices_first"
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val K_SEEN = "flutter.asfar_notices_seen_v1"
        private const val K_SINCE = "flutter.asfar_notices_since_v1"
        private const val K_DAY = "flutter.asfar_notices_day_"
        private const val PER_DAY = 3L
        private const val CHANNEL = "library_news"
        private const val FEED = "https://raw.githubusercontent.com/Mustafa7310/asfar-flutter/packs/notifications.json"
        private val PATTERNS = listOf(
            "yyyy-MM-dd'T'HH:mm:ss'Z'",
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            "yyyy-MM-dd'T'HH:mm:ssXXX",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd"
        )

        /** كل ست ساعات مع اتصال، مرة واحدة عند التثبيت/التحديث، ويحفظ الجدول القائم. */
        fun schedule(context: Context) {
            val net = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()
            val periodic = PeriodicWorkRequestBuilder<NoticesWorker>(6, TimeUnit.HOURS)
                .setConstraints(net)
                .build()
            WorkManager.getInstance(context)
                .enqueueUniquePeriodicWork(WORK_NAME, ExistingPeriodicWorkPolicy.KEEP, periodic)
            val first = OneTimeWorkRequestBuilder<NoticesWorker>().setConstraints(net).build()
            WorkManager.getInstance(context)
                .enqueueUniqueWork(WORK_FIRST, ExistingWorkPolicy.KEEP, first)
        }
    }
}
