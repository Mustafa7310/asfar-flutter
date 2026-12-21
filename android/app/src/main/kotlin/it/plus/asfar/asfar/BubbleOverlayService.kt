package it.plus.asfar.asfar

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.ServiceInfo
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.util.TypedValue
import android.view.ContextThemeWrapper
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewOutlineProvider
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterTextureView
import io.flutter.embedding.android.FlutterView
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.JSONMethodCodec
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import kotlin.math.abs

/**
 * Foreground service that draws the floating notebook and Abd bubbles over
 * other apps (TYPE_APPLICATION_OVERLAY) and, on a tap, a floating, draggable
 * and resizable window that hosts the real Flutter screen (Abd chat or the
 * notebook) in a cached secondary FlutterEngine, so the full app is never
 * pulled to the foreground.
 *
 * The last synced state is kept in this service's own SharedPreferences so
 * the bubbles survive process death and can be restored after boot. The
 * outcome of the last attempt is written to the "status" key
 * (ok / no_overlay / add_failed) and read by BubblesChannel.
 */
class BubbleOverlayService : Service() {

    companion object {
        const val PREFS = "asfar_bubbles"
        private const val CHANNEL_ID = "asfar_bubbles"
        private const val NOTIF_ID = 4201
        private const val WINDOW_CHANNEL = "asfar/bubble_window"
        private const val DART_LIBRARY = "package:asfar/core/bubbles.dart"
    }

    private lateinit var wm: WindowManager
    private lateinit var prefs: SharedPreferences
    private var nbView: View? = null
    /** نسبة موضع الفقاعة من عرض النافذة، من جهة القراءة. */
    private val ANCHOR_FRAC = 0.25f

    private var nbParams: WindowManager.LayoutParams? = null
    private var abdParams: WindowManager.LayoutParams? = null
    private var openOrigX = 0
    private var openOrigY = 0
    private var openBubbleSize = 0
    private var abdView: View? = null
    private var accent: Int = 0xFFFF5100.toInt()
    private var onAccent: Int = 0xFFFFFFFF.toInt()
    private var bgColor: Int = 0xFF000000.toInt()
    private var abdSuppressed = false
    private val windowChannels = mutableMapOf<String, MethodChannel>()

    // Floating window state.
    private var panel: FrameLayout? = null
    private var panelParams: WindowManager.LayoutParams? = null
    private var panelKind: String? = null
    private var panelFlutterView: FlutterView? = null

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
        bgColor = prefs.getInt("bg", bgColor)
        startForegroundWithNotification()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            "sync" -> {
                accent = intent.getIntExtra("accent", accent)
                onAccent = intent.getIntExtra("onAccent", onAccent)
                bgColor = intent.getIntExtra("bg", bgColor)
                prefs.edit().putInt("bg", bgColor).apply()
                // The open window and its cached engine follow the app theme.
                panel?.background?.let { (it as? GradientDrawable)?.apply { setColor(bgColor); setStroke(dp(2f), accent) } }
                windowChannels.values.forEach { try { it.invokeMethod("reloadTheme", null) } catch (_: Exception) {} }
                val nb = intent.getBooleanExtra("notebook", false)
                val abd = intent.getBooleanExtra("abd", false)
                prefs.edit().putBoolean("notebook", nb).putBoolean("abd", abd).putInt("accent", accent).putInt("on_accent", onAccent).apply()
                applyState(nb, abd)
            }
            "abd_hidden" -> {
                abdSuppressed = intent.getBooleanExtra("hidden", false)
                if (abdSuppressed && panelKind == "ai") closePanel()
                abdView?.visibility = if (abdSuppressed) View.GONE else View.VISIBLE
            }
            else -> {
                // Restart (process death, boot): replay the last synced state.
                applyState(prefs.getBoolean("notebook", false), prefs.getBoolean("abd", false))
            }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        closePanel(notify = false)
        removeBubble(nbView); nbView = null
        removeBubble(abdView); abdView = null
        for (key in listOf("ai", "notes")) {
            val e = FlutterEngineCache.getInstance().get(engineKey(key))
            if (e != null) {
                FlutterEngineCache.getInstance().remove(engineKey(key))
                e.destroy()
            }
        }
        super.onDestroy()
    }

    private fun setStatus(s: String) {
        prefs.edit().putString("status", s).apply()
    }

    private fun applyState(nb: Boolean, abd: Boolean) {
        if (!nb && !abd) {
            setStatus("ok")
            stopSelf()
            return
        }
        // Permission can be revoked at any time from the system settings;
        // addView would throw, so check first and say why nothing shows.
        if (!Settings.canDrawOverlays(this)) {
            setStatus("no_overlay")
            removeBubble(nbView); nbView = null
            removeBubble(abdView); abdView = null
            closePanel()
            stopSelf()
            return
        }
        var failed = false
        if (nb && nbView == null) { nbView = addNotebookBubble(); if (nbView == null) failed = true }
        if (!nb && nbView != null) { removeBubble(nbView); nbView = null; if (panelKind == "notes") closePanel() }
        if (abd && abdView == null) { abdView = addAbdBubble(); if (abdView == null) failed = true }
        abdView?.visibility = if (abdSuppressed) View.GONE else View.VISIBLE
        if (!abd && abdView != null) { removeBubble(abdView); abdView = null; if (panelKind == "ai") closePanel() }
        // A new accent repaints existing bubbles.
        nbView?.background?.let { (it as? GradientDrawable)?.setColor(accent) }
        abdView?.background?.let { (it as? GradientDrawable)?.setColor(accent) }
        (abdView as? FrameLayout)?.getChildAt(0)?.let { (it as? TextView)?.setTextColor(onAccent) }
        (nbView as? FrameLayout)?.getChildAt(0)?.let { (it as? ImageView)?.setColorFilter(onAccent) }
        setStatus(if (failed) "add_failed" else "ok")
    }

    private fun removeBubble(v: View?) {
        if (v != null) try { wm.removeView(v) } catch (_: Exception) {}
    }

    private fun ovalAccent(): GradientDrawable =
        GradientDrawable().apply { shape = GradientDrawable.OVAL; setColor(accent) }

    private fun bubbleParams(size: Int): WindowManager.LayoutParams =
        WindowManager.LayoutParams(
            size, size,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        ).apply { gravity = Gravity.TOP or Gravity.LEFT }

    /** Adds a bubble view; null when the system refuses (permission, MIUI). */
    private fun addOverlay(v: View, p: WindowManager.LayoutParams): View? =
        try { wm.addView(v, p); v } catch (_: Exception) { null }

    private fun addNotebookBubble(): View? {
        val d = resources.displayMetrics.density
        val size = dp(34f) // 70% of the old 48dp
        val icon = dp(17f)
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
        val p = bubbleParams(size).apply {
            x = prefs.getInt("nb_x", dp(20f))
            y = prefs.getInt("nb_y", defaultY(size, bottomDp = 110))
        }
        nbParams = p
        attachDrag(fl, p, size, "nb", kindOf = "notes") { showPanel("notes") }
        return addOverlay(fl, p)
    }

    private fun addAbdBubble(): View? {
        val d = resources.displayMetrics.density
        val size = dp(34f) // same size as the notebook bubble
        val fl = FrameLayout(this).apply {
            background = ovalAccent()
            elevation = 6 * d
            addView(TextView(context).apply {
                text = "א"
                // dp, not sp: the system font scale must not enlarge the glyph.
                setTextSize(TypedValue.COMPLEX_UNIT_DIP, 17f)
                setTextColor(onAccent)
                includeFontPadding = false
                gravity = Gravity.CENTER
            }, FrameLayout.LayoutParams(size, size))
        }
        val width = resources.displayMetrics.widthPixels
        val p = bubbleParams(size).apply {
            x = prefs.getInt("abd_x", width - size - dp(16f))
            y = prefs.getInt("abd_y", defaultY(size, bottomDp = 90))
        }
        abdParams = p
        attachDrag(fl, p, size, "abd", kindOf = "ai") { showPanel("ai") }
        return addOverlay(fl, p)
    }

    /**
     * مرساة الفقاعة الثابتة: خط الربع أفقيًا من جهة القراءة (اليمين في العربية)
     * ومنتصف الارتفاع رأسيًا. نسبية لا بكسلات، فتتحرك مع تغيّر العرض.
     */
    private fun anchorX(winX: Int, winW: Int, size: Int): Int {
        val left = winX + winW * (1f - ANCHOR_FRAC) - size / 2f
        val maxX = (resources.displayMetrics.widthPixels - size).coerceAtLeast(0)
        return left.toInt().coerceIn(0, maxX)
    }

    private fun anchorY(size: Int): Int =
        (resources.displayMetrics.heightPixels / 2 - size / 2).coerceAtLeast(0)

    /** يثبّت الفقاعة على المرساة فوق النافذة المفتوحة، ويتبع تغيّر عرضها. */
    private fun syncBubbleToPanel() {
        val pp = panelParams ?: return
        val kind = panelKind ?: return
        val bp = if (kind == "ai") abdParams else nbParams
        val bv = if (kind == "ai") abdView else nbView
        if (bp == null || bv == null) return
        val size = dp(34f)
        bp.x = anchorX(pp.x, pp.width, size)
        bp.y = (pp.y - size - dp(6f)).coerceAtLeast(0)
        try { wm.updateViewLayout(bv, bp) } catch (_: Exception) {}
    }

    /** y so the bubble's bottom edge sits bottomDp above the screen bottom. */
    private fun defaultY(size: Int, bottomDp: Int): Int {
        val h = resources.displayMetrics.heightPixels
        val margin = dp(bottomDp.toFloat())
        return (h - margin - size).coerceAtLeast(0)
    }

    /** Immediate drag with no animation; on release, dock to the nearest
     *  horizontal edge. A touch that never passed the slop is a tap. */
    private fun attachDrag(target: View, p: WindowManager.LayoutParams, size: Int, key: String, kindOf: String, onTap: () -> Unit) {
        val slop = dp(8f)
        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var moved = false
        var longPressed = false
        val longPress = Runnable {
            if (!moved) {
                longPressed = true
                // Long press: open this section inside the app.
                if (panelKind == kindOf) closePanel()
                openApp(if (kindOf == "ai") "ai" else "notebook")
            }
        }
        target.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> {
                    downX = e.rawX; downY = e.rawY; startX = p.x; startY = p.y; moved = false; longPressed = false
                    target.postDelayed(longPress, android.view.ViewConfiguration.getLongPressTimeout().toLong())
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val dx = (e.rawX - downX).toInt()
                    val dy = (e.rawY - downY).toInt()
                    if (!moved && !longPressed && (abs(dx) > slop || abs(dy) > slop)) { moved = true; target.removeCallbacks(longPress) }
                    if (moved) {
                        val m = resources.displayMetrics
                        p.x = (startX + dx).coerceIn(0, (m.widthPixels - size).coerceAtLeast(0))
                        p.y = (startY + dy).coerceIn(0, (m.heightPixels - size).coerceAtLeast(0))
                        try { wm.updateViewLayout(target, p) } catch (_: Exception) {}
                        if (panelKind == kindOf) placePanelUnder(p, size)
                    }
                    true
                }
                MotionEvent.ACTION_UP -> {
                    target.removeCallbacks(longPress)
                    if (longPressed) {
                        // already handled by the long press
                    } else if (moved) {
                        val width = resources.displayMetrics.widthPixels
                        val edge = dp(16f)
                        // While its window is open the bubble stays where it was dropped (centred above the window).
                        if (panelKind != kindOf) p.x = if (p.x + size / 2 < width / 2) edge else width - size - edge
                        try { wm.updateViewLayout(target, p) } catch (_: Exception) {}
                        if (panelKind == kindOf) placePanelUnder(p, size)
                        else prefs.edit().putInt(key + "_x", p.x).putInt(key + "_y", p.y).apply()
                    } else {
                        onTap()
                    }
                    true
                }
                MotionEvent.ACTION_CANCEL -> { target.removeCallbacks(longPress); true }
                else -> false
            }
        }
    }

    // ---- Floating window (draggable + resizable) ---------------------------

    private fun engineKey(kind: String) = "asfar_bubble_$kind"

    /** The cached secondary engine for a window kind ("ai" or "notes"). */
    private fun engineFor(kind: String): FlutterEngine? {
        FlutterEngineCache.getInstance().get(engineKey(kind))?.let { return it }
        return try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationComplete(applicationContext, null)
            val e = FlutterEngine(applicationContext)
            // A secondary engine has no activity-bound platform plugin, so copy
            // and paste inside the floating window need their own handler.
            MethodChannel(e.dartExecutor.binaryMessenger, "flutter/platform", JSONMethodCodec.INSTANCE).setMethodCallHandler { call, res ->
                val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                when (call.method) {
                    "Clipboard.setData" -> {
                        val t = (call.arguments as? JSONObject)?.optString("text") ?: ""
                        try { cm.setPrimaryClip(ClipData.newPlainText("asfar", t)) } catch (_: Exception) {}
                        res.success(null)
                    }
                    "Clipboard.getData" -> {
                        val t = try { cm.primaryClip?.getItemAt(0)?.coerceToText(this)?.toString() } catch (_: Exception) { null }
                        if (t == null) res.success(null) else res.success(JSONObject().put("text", t))
                    }
                    "Clipboard.hasStrings" -> {
                        val has = try { cm.hasPrimaryClip() && (cm.primaryClip?.itemCount ?: 0) > 0 } catch (_: Exception) { false }
                        res.success(JSONObject().put("value", has))
                    }
                    else -> res.success(null)
                }
            }
            val wch = MethodChannel(e.dartExecutor.binaryMessenger, WINDOW_CHANNEL)
            windowChannels[kind] = wch
            wch.setMethodCallHandler { call, res ->
                when (call.method) {
                    "close" -> { closePanel(); res.success(null) }
                    "openApp" -> { openApp(if (kind == "ai") "ai" else "notebook"); closePanel(); res.success(null) }
                    else -> res.notImplemented()
                }
            }
            val fn = if (kind == "ai") "bubbleMainAi" else "bubbleMainNotes"
            e.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), DART_LIBRARY, fn)
            )
            FlutterEngineCache.getInstance().put(engineKey(kind), e)
            e
        } catch (_: Exception) {
            null
        }
    }

    private fun showPanel(kind: String) {
        if (panelKind == kind && panel != null) { closePanel(); return } // tap again hides
        closePanel()
        if (!Settings.canDrawOverlays(this)) { setStatus("no_overlay"); return }
        val engine = engineFor(kind) ?: run { openApp(if (kind == "ai") "ai" else "notebook"); return }
        val m = resources.displayMetrics
        val minW = dp(240f)
        val minH = dp(280f)
        val maxW = m.widthPixels
        val maxH = m.heightPixels
        val bubP = (if (kind == "ai") abdParams else nbParams)
        val bubV = (if (kind == "ai") abdView else nbView)
        val bsize = dp(34f)
        // الفقاعة إلى مرساتها الثابتة (خط الربع أفقيًا، منتصف الشاشة رأسيًا)،
        // والنافذة تُفتح تحتها ومركزها تحت مركزها.
        openOrigX = bubP?.x ?: 0; openOrigY = bubP?.y ?: 0; openBubbleSize = bsize
        if (bubP != null && bubV != null) {
            bubP.x = anchorX(0, maxW, bsize)
            bubP.y = anchorY(bsize)
            try { wm.updateViewLayout(bubV, bubP) } catch (_: Exception) {}
        }
        val topY = (bubP?.y ?: anchorY(bsize)) + bsize + dp(6f)
        val w = prefs.getInt("win_w2", (maxW * 0.80f).toInt()).coerceIn(minW, maxW)
        val h = prefs.getInt("win_h2", (maxH * 0.75f).toInt()).coerceIn(minH, (maxH - topY).coerceAtLeast(minH))

        val bg = GradientDrawable().apply {
            cornerRadius = dp(16f).toFloat()
            setColor(bgColor)
            setStroke(dp(2f), accent)
        }
        val root = FrameLayout(this).apply {
            background = bg
            clipToOutline = true
            outlineProvider = ViewOutlineProvider.BACKGROUND
            elevation = 12 * m.density
        }
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }

        val p = WindowManager.LayoutParams(
            w, h,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.LEFT
            softInputMode = WindowManager.LayoutParams.SOFT_INPUT_ADJUST_PAN
            x = ((bubP?.x ?: 0) + bsize / 2 - w / 2).coerceIn(0, (maxW - w).coerceAtLeast(0))
            y = topY
        }


        try { windowChannels[kind]?.invokeMethod("reloadTheme", null) } catch (_: Exception) {}
        val fv = FlutterView(ContextThemeWrapper(this, android.R.style.Theme_DeviceDefault), FlutterTextureView(this))
        fv.attachToFlutterEngine(engine)
        engine.lifecycleChannel.appIsResumed()
        col.addView(fv, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))
        root.addView(col, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))

        val grip = ResizeGrip(this, onAccentColor = accent).also { attachResize(it, p, root, minW, minH) }
        root.addView(grip, FrameLayout.LayoutParams(dp(32f), dp(32f), Gravity.BOTTOM or Gravity.RIGHT))

        if (addOverlay(root, p) == null) {
            fv.detachFromFlutterEngine()
            setStatus("add_failed")
            return
        }
        panel = root; panelParams = p; panelKind = kind; panelFlutterView = fv
    }

    private fun closePanel(notify: Boolean = true) {
        val v = panel ?: return
        panelFlutterView?.let {
            try { it.detachFromFlutterEngine() } catch (_: Exception) {}
        }
        val kind = panelKind
        if (kind != null) {
            FlutterEngineCache.getInstance().get(engineKey(kind))?.lifecycleChannel?.appIsPaused()
        }
        removeBubble(v)
        // Put the bubble back exactly where it was before the window opened.
        val bp = if (kind == "ai") abdParams else nbParams
        val bv = if (kind == "ai") abdView else nbView
        if (kind != null && bp != null && bv != null) {
            bp.x = openOrigX; bp.y = openOrigY
            try { wm.updateViewLayout(bv, bp) } catch (_: Exception) {}
        }
        panel = null; panelParams = null; panelKind = null; panelFlutterView = null
        if (notify) BubblesChannel.onWindowClosed()
    }

    /** Keeps the open window glued to its bubble while the bubble is dragged:
     *  it follows horizontally (centred under the bubble) and vertically, moving
     *  above the bubble when there is no room below, so the two never separate. */
    private fun placePanelUnder(bp: WindowManager.LayoutParams, size: Int) {
        val pp = panelParams ?: return
        val v = panel ?: return
        val m = resources.displayMetrics
        pp.x = (bp.x + size / 2 - pp.width / 2).coerceIn(0, (m.widthPixels - pp.width).coerceAtLeast(0))
        val below = bp.y + size + dp(6f)
        val above = bp.y - pp.height - dp(6f)
        pp.y = if (below + pp.height <= m.heightPixels || above < 0) {
            below.coerceAtMost((m.heightPixels - dp(120f)).coerceAtLeast(0))
        } else {
            above.coerceAtLeast(0)
        }
        pp.height = pp.height.coerceAtMost((m.heightPixels - pp.y).coerceAtLeast(dp(120f)))
        try { wm.updateViewLayout(v, pp) } catch (_: Exception) {}
    }

    private fun attachWindowDrag(handle: View, p: WindowManager.LayoutParams, target: View) {
        var downX = 0f; var downY = 0f; var startX = 0; var startY = 0
        handle.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { downX = e.rawX; downY = e.rawY; startX = p.x; startY = p.y; true }
                MotionEvent.ACTION_MOVE -> {
                    val m = resources.displayMetrics
                    p.x = (startX + (e.rawX - downX).toInt()).coerceIn(0, (m.widthPixels - p.width).coerceAtLeast(0))
                    p.y = (startY + (e.rawY - downY).toInt()).coerceIn(0, (m.heightPixels - dp(40f)).coerceAtLeast(0))
                    try { wm.updateViewLayout(target, p) } catch (_: Exception) {}
                    // الفقاعة ونافذتها حركة واحدة: تحريك النافذة يجرّ الفقاعة معها.
                    syncBubbleToPanel()
                    true
                }
                MotionEvent.ACTION_UP -> {
                    prefs.edit().putInt("win_x", p.x).putInt("win_y", p.y).apply()
                    true
                }
                else -> false
            }
        }
    }

    private fun attachResize(grip: View, p: WindowManager.LayoutParams, target: View, minW: Int, minH: Int) {
        var downX = 0f; var downY = 0f; var startW = 0; var startH = 0
        grip.setOnTouchListener { _, e ->
            when (e.action) {
                MotionEvent.ACTION_DOWN -> { downX = e.rawX; downY = e.rawY; startW = p.width; startH = p.height; true }
                MotionEvent.ACTION_MOVE -> {
                    val m = resources.displayMetrics
                    p.width = (startW + (e.rawX - downX).toInt()).coerceIn(minW, (m.widthPixels - p.x).coerceAtLeast(minW))
                    p.height = (startH + (e.rawY - downY).toInt()).coerceIn(minH, (m.heightPixels - p.y).coerceAtLeast(minH))
                    try { wm.updateViewLayout(target, p) } catch (_: Exception) {}
                    syncBubbleToPanel()
                    true
                }
                MotionEvent.ACTION_UP -> {
                    prefs.edit().putInt("win_w2", p.width).putInt("win_h2", p.height).apply()
                    syncBubbleToPanel()
                    true
                }
                else -> false
            }
        }
    }

    /** Small diagonal-lines grip drawn in the window's bottom-right corner. */
    private class ResizeGrip(ctx: Context, onAccentColor: Int) : View(ctx) {
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = onAccentColor
            strokeWidth = 2f * ctx.resources.displayMetrics.density
            strokeCap = Paint.Cap.ROUND
        }
        override fun onDraw(c: Canvas) {
            val w = width.toFloat(); val h = height.toFloat(); val pad = 8f * resources.displayMetrics.density
            c.drawLine(w - pad, h - pad * 2.2f, w - pad * 2.2f, h - pad, paint)
            c.drawLine(w - pad, h - pad * 1.2f, w - pad * 1.2f, h - pad, paint)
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
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIF_ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIF_ID, n)
        }
    }
}
