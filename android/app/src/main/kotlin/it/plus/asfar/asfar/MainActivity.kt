package it.plus.asfar.asfar

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        BubblesChannel.register(this, flutterEngine)
        // فحص إشعارات المكتبة في الخلفية بلا خادم: كل ست ساعات، وعند التثبيت/التحديث مرة.
        NoticesWorker.schedule(applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "asfar/media").setMethodCallHandler { call, result ->
            if (call.method == "saveImage") {
                val path = call.argument<String>("path") ?: return@setMethodCallHandler result.error("args", "path", null)
                val name = call.argument<String>("name") ?: "asfar.png"
                Thread {
                    try {
                        val r = saveImageToGallery(path, name)
                        runOnUiThread { result.success(r) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("save", e.message ?: e.toString(), null) }
                    }
                }.start()
            } else if (call.method == "saveFile") {
                val path = call.argument<String>("path") ?: return@setMethodCallHandler result.error("args", "path", null)
                val name = call.argument<String>("name") ?: "asfar"
                val mime = call.argument<String>("mime") ?: "application/octet-stream"
                Thread {
                    try {
                        val r = saveFileToDownloads(path, name, mime)
                        runOnUiThread { result.success(r) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("save", e.message ?: e.toString(), null) }
                    }
                }.start()
            } else result.notImplemented()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "asfar/update_worker").setMethodCallHandler { call, result ->
            if (call.method == "schedule") { UpdateCheckWorker.schedule(applicationContext); result.success(null) }
            else result.notImplemented()
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        BubblesChannel.unregister()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra("asfar_open")?.let {
            BubblesChannel.onBubbleTap(it)
            intent.removeExtra("asfar_open")
        }
    }

    /// يحفظ ملفًا (PDF / Markdown / JSON) في Download/Asfar: MediaStore على Android 10+،
    /// وما قبله ملف مباشر مع مسح الوسائط. يعيد true فقط بعد التأكد أن السجل ظاهر وحجمه أكبر من صفر.
    /// مجموعة Downloads في MediaProvider ترفض أي مسار لا يبدأ بـ Download/ (استثناء IllegalArgumentException)،
    /// فالمسار هنا Download/Asfar لا Documents/Asfar.
    private fun saveFileToDownloads(path: String, rawName: String, mime: String): Boolean {
        // لا اسم بلا امتداد: يُؤخذ من الملف نفسه، وإلا من نوعه.
        val name = ensureExtension(rawName, path, mime)
        val src = File(path)
        if (!src.exists() || src.length() == 0L) return false
        if (Build.VERSION.SDK_INT >= 29) {
            val cv = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, name)
                put(MediaStore.Downloads.MIME_TYPE, mime)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/Asfar")
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, cv) ?: return false
            try {
                resolver.openOutputStream(uri)?.use { out -> src.inputStream().use { it.copyTo(out, 1 shl 16) } } ?: return false
                resolver.update(uri, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
            } catch (e: Throwable) {
                resolver.delete(uri, null, null)
                throw e
            }
            resolver.query(uri, arrayOf(MediaStore.Downloads.SIZE, MediaStore.Downloads.IS_PENDING), null, null, null)?.use { c ->
                if (c.moveToFirst()) return c.getLong(0) > 0 && c.getInt(1) == 0
            }
            return false
        }
        if (checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), 4411)
            throw IllegalStateException("permission")
        }
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "Asfar")
        if (!dir.exists()) dir.mkdirs()
        val dst = File(dir, name)
        src.copyTo(dst, true)
        MediaScannerConnection.scanFile(applicationContext, arrayOf(dst.absolutePath), arrayOf(mime), null)
        return dst.exists() && dst.length() > 0
    }

    /// يضمن امتدادًا في الاسم: من الملف إن وُجد، وإلا من نوعه.
    private fun ensureExtension(name: String, path: String, mime: String): String {
        val n = name.trim().ifEmpty { "ملف" }
        val dot = n.lastIndexOf('.')
        if (dot in 1 until n.length - 1) return n
        val fromPath = File(path).name.substringAfterLast('.', "")
        val ext = when {
            fromPath.isNotEmpty() && fromPath.length <= 6 -> fromPath
            mime == "application/pdf" -> "pdf"
            mime == "text/markdown" -> "md"
            mime == "application/json" -> "json"
            mime == "text/plain" -> "txt"
            mime == "image/png" -> "png"
            mime == "image/jpeg" -> "jpg"
            mime.startsWith("image/") -> mime.substringAfter("image/")
            mime.startsWith("audio/") -> mime.substringAfter("audio/")
            mime.startsWith("video/") -> mime.substringAfter("video/")
            else -> ""
        }
        return if (ext.isEmpty()) n else "$n.$ext"
    }

    /// يحفظ PNG في المعرض: Android 10+ عبر MediaStore (IS_PENDING حتى اكتمال الكتابة)، وما قبله بملف في Pictures/Asfar ومسح الوسائط.
    /// يعيد true فقط بعد التأكد أن السجل ظاهر في MediaStore وحجمه أكبر من صفر.
    private fun saveImageToGallery(path: String, rawName: String): Boolean {
        val name = ensureExtension(rawName, path, "image/png")
        val src = File(path)
        if (!src.exists() || src.length() == 0L) return false
        if (Build.VERSION.SDK_INT >= 29) {
            val cv = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, name)
                put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Asfar")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val resolver = contentResolver
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, cv) ?: return false
            try {
                resolver.openOutputStream(uri)?.use { out -> src.inputStream().use { it.copyTo(out, 1 shl 16) } } ?: return false
                val done = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
                resolver.update(uri, done, null, null)
            } catch (e: Throwable) {
                resolver.delete(uri, null, null)
                throw e
            }
            resolver.query(uri, arrayOf(MediaStore.Images.Media.SIZE, MediaStore.Images.Media.IS_PENDING), null, null, null)?.use { c ->
                if (c.moveToFirst()) return c.getLong(0) > 0 && c.getInt(1) == 0
            }
            return false
        }
        if (checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), 4411)
            throw IllegalStateException("permission")
        }
        val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "Asfar")
        if (!dir.exists()) dir.mkdirs()
        val dst = File(dir, name)
        src.copyTo(dst, true)
        MediaScannerConnection.scanFile(applicationContext, arrayOf(dst.absolutePath), arrayOf("image/png"), null)
        return dst.exists() && dst.length() > 0
    }
}
