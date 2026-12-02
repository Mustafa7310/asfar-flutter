package it.plus.asfar.asfar

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.TextView
import kotlin.math.abs

/**
 * Foreground service that draws the floating notebook and Abd bubbles over
 * other apps (TYPE_APPLICATION_OVERLAY). Look matches the 0.10.8 page:
 * notebook 48dp circle, draggable with edge docking; Abd 46dp circle with a
 * white Hebrew aleph at 24sp; both use the theme accent pushed from Flutter.
 * The last synced state is kept in this service's own SharedPreferences so
 * the bubbles survive process death and can be restored after boot.
 */
class BubbleOverlayService : Service() {

    companion object {
        const val PREFS = "asfar_bubbles"
        private const val CHANNEL_ID = "asfar_bubbles"
        private const val NOTIF_ID = 4201
    }

    private lateinit var wm: WindowManager
    private lateinit var prefs: SharedPreferences
    private var nbView: View? = null
    private var abdView: View? = null
    private var accent: Int = 0xFFFF5100.toInt()
    private var onAccent: Int = 0xFFFFFFFF.toInt()

    /** dp -> px with the real display density (the page's CSS px are dp). */
    private fun dp(v: Float): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, resources.displayMetrics).toInt()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        accent = prefs.getInt("accent", accent)
        onAccent = prefs.getInt("on_accent", onAccent)
        startForegroundWithNotification()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            "sync" -> {
                accent = intent.getIntExtra("accent", accent)
                onAccent = intent.getIntExtra("onAccent", onAccent)
                val nb = intent.getBooleanExtra("notebook", false)
                val abd = intent.getBooleanExtra("abd", false)
                prefs.edit().putBoolean("notebook", nb).putBoolean("abd", abd).putInt("accent", accent).putInt("on_accent", onAccent).apply()
                applyState(nb, abd)
            }
            else -> {
                // Restart (process death, boot): replay the last synced state.
                val nb = prefs.getBoolean("notebook", false)
                val abd = prefs.getBoolean("abd", false)
                applyState(nb, abd)
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        removeBubble(nbView); nbView = null
        removeBubble(abdView); abdView = null
        super.onDestroy()
    }

    private fun applyState(nb: Boolean, abd: Boolean) {
        if (!nb && !abd) {
            stopSelf()
            return
        }
        if (nb && nbView == null) nbView = addNotebookBubble()
        if (!nb && nbView != null) { removeBubble(nbView); nbView = null }
        if (abd && abdView == null) abdView = addAbdBubble()
        if (!abd && abdView != null) { removeBubble(abdView); abdView = null }
        // A new accent repaints existing bubbles.
        nbView?.background?.let { (it as? GradientDrawable)?.setColor(accent) }
        abdView?.background?.let { (it as? GradientDrawable)?.setColor(accent) }
        (abdView as? FrameLayout)?.getChildAt(0)?.let { (it as? TextView)?.setTextColor(onAccent) }
        (nbView as? FrameLayout)?.getChildAt(0)?.let { (it as? ImageView)?.setColorFilter(onAccent) }
    }

    private fun removeBubble(v: View?) {
        if (v != null) try { wm.removeView(v) } catch (_: Exception) {}
    }

    private fun ovalAccent(): GradientDrawable =
        GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(accent) }

    private fun overlayParams(size: Int, right: Boolean): WindowManager.LayoutParams =
        WindowManager.LayoutParams(
            size, size,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        ).apply { gravity = Gravity.TOP or (if (right) Gravity.RIGHT else Gravity.LEFT) }

    private fun addNotebookBubble(): View {
        val d = resources.displayMetrics.density
        val size = dp(48f)
        val icon = dp(24f)
        val fl = FrameLayout(this).apply {
            background = ovalAccent()
            elevation = 6 * d
            addView(ImageView(context).apply {
                setImageResource(R.drawable.ic_bubble_notebook)
                scaleType = ImageView.ScaleType.FIT_CENTER
                adjustViewBounds = false
                setColorFilter(onAccent)
            }, FrameLayout.LayoutParams(icon, icon, Gravity.CENTER))
        }
        val p = overlayParams(size, right = false).apply {
            x = prefs.getInt("nb_x", dp(20f))
            y = prefs.getInt("nb_y", defaultY(size, bottomDp = 110))
        }
        attachDrag(fl, p, size, "nb") { openApp("notebook") }
        wm.addView(fl, p)
        return fl
    }

    private fun addAbdBubble(): View {
        val d = resources.displayMetrics.density
        val size = dp(46f)
        val fl = FrameLayout(this).apply {
            background = ovalAccent()
            elevation = 6 * d
            addView(TextView(context).apply {
                text = "א"
                // dp, not sp: the system font scale must not enlarge the glyph (page: 24px).
                setTextSize(TypedValue.COMPLEX_UNIT_DIP, 24f)
                setTextColor(onAccent)
                includeFontPadding = false
                gravity = Gravity.CENTER
            }, FrameLayout.LayoutParams(size, size))
        }
        val p = overlayParams(size, right = true).apply {
            x = dp(16f)
            y = defaultY(size, bottomDp = 90)
        }
        fl.setOnClickListener { openApp("ai") }
        wm.addView(fl, p)
        return fl
    }

    /** y so the bubble's bottom edge sits bottomDp above the screen bottom. */
    private fun defaultY(size: Int, bottomDp: Int): Int {
        val h = resources.displayMetrics.heightPixels
        val margin = dp(bottomDp.toFloat())
        return (h - margin - size).coerceAtLeast(0)
    }

    /** Immediate drag with no animation; on release, dock to the nearest
     *  horizontal edge (the page's nb41-docked state). A touch that never
     *  passed the slop is a tap. */
    private fun attachDrag(target: View, p: WindowManager.LayoutParams, size: Int, key: String, onTap: () -> Unit) {
        val d = resources.displayMetrics.density
        val slop = dp(8f)
        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var moved = false
        target.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    downX = e.rawX; downY = e.rawY; startX = p.x; startY = p.y; moved = false
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (e.rawX - downX).toInt()
                    val dy = (e.rawY - downY).toInt()
                    if (!moved && (abs(dx) > slop || abs(dy) > slop)) moved = true
                    if (moved) {
                        p.x = startX + dx
                        p.y = startY + dy
                        try { wm.updateViewLayout(target, p) } catch (_: Exception) {}
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    if (moved) {
                        val width = resources.displayMetrics.widthPixels
                        val edge = dp(20f)
                        p.x = if (p.x + size / 2 < width / 2) edge else width - size - edge
                        try { wm.updateViewLayout(target, p) } catch (_: Exception) {}
                        prefs.edit().putInt(key + "_x", p.x).putInt(key + "_y", p.y).apply()
                    } else {
                        onTap()
                    }
                    true
                }
                else -> false
            }
        }
    }

    private fun openApp(target: String) {
        val i = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra("asfar_open", target)
        }
        if (i != null) try { startActivity(i) } catch (_: Exception) {}
        BubblesChannel.onBubbleTap(target) // live engine gets the tap at once
    }

    private fun startForegroundWithNotification() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "فقاعات أسفار", NotificationManager.IMPORTANCE_MIN)
            )
        }
        val pi = PendingIntent.getActivity(
            this, 0, packageManager.getLaunchIntentForPackage(packageName),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val n = builder
            .setSmallIcon(R.drawable.ic_bubble_notebook)
            .setContentTitle("فقاعات أسفار")
            .setContentText("المس الفقاعة لفتح أسفار")
            .setContentIntent(pi)
            .setOngoing(true)
            .build()
        startForeground(NOTIF_ID, n)
    }
}
