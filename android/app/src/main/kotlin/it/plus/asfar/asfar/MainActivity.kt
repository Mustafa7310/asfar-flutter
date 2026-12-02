package it.plus.asfar.asfar

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        BubblesChannel.register(this, flutterEngine)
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
}
