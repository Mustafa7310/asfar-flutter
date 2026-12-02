package it.plus.asfar.asfar

import android.content.Context
import android.speech.tts.TextToSpeech
import android.speech.tts.Voice
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * MethodChannel "asfar/tts": the Android engine behind the voice settings screen
 * (page: Web Speech API). Dart -> native:
 *   voices {lang}                      -> List<String> voice names for that language prefix
 *   speak {text, lang, rate, pitch, voice} -> null (queues the text)
 *   stop                               -> null
 * Uses the system TextToSpeech engine: free, no model download by the app.
 */
object TtsChannel : MethodChannel.MethodCallHandler {
    private const val NAME = "asfar/tts"
    private var channel: MethodChannel? = null
    private var tts: TextToSpeech? = null
    private var ready = false
    private var appCtx: Context? = null

    fun register(ctx: Context, engine: FlutterEngine) {
        appCtx = ctx.applicationContext
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, NAME)
        ch.setMethodCallHandler(this)
        channel = ch
    }

    fun unregister() {
        channel?.setMethodCallHandler(null)
        channel = null
        try { tts?.stop(); tts?.shutdown() } catch (_: Exception) {}
        tts = null
        ready = false
    }

    private fun withTts(block: (TextToSpeech) -> Unit, onFail: () -> Unit) {
        val existing = tts
        if (existing != null && ready) { block(existing); return }
        val ctx = appCtx ?: return onFail()
        if (existing != null) { onFail(); return }
        tts = TextToSpeech(ctx) { status ->
            ready = status == TextToSpeech.SUCCESS
            val t = tts
            if (ready && t != null) block(t) else onFail()
        }
    }

    private fun voicesFor(t: TextToSpeech, lang: String): List<Voice> =
        try {
            (t.voices ?: emptySet()).filter { it.locale.language.equals(lang, true) || it.locale.toLanguageTag().lowercase().startsWith(lang) }
                .sortedBy { it.name }
        } catch (_: Exception) { emptyList() }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "voices" -> {
                val lang = (call.argument<String>("lang") ?: "ar").lowercase()
                var answered = false
                withTts({ t -> if (!answered) { answered = true; result.success(voicesFor(t, lang).map { it.name }) } },
                        { if (!answered) { answered = true; result.success(emptyList<String>()) } })
            }
            "speak" -> {
                val text = call.argument<String>("text") ?: ""
                val lang = (call.argument<String>("lang") ?: "ar").lowercase()
                val rate = (call.argument<Double>("rate") ?: 1.0).toFloat()
                val pitch = (call.argument<Double>("pitch") ?: 0.9).toFloat()
                val voice = call.argument<String>("voice") ?: ""
                var answered = false
                withTts({ t ->
                    try {
                        val list = voicesFor(t, lang)
                        val pick = list.firstOrNull { it.name == voice }
                        if (pick != null) t.voice = pick else t.language = Locale.forLanguageTag(lang)
                        t.setSpeechRate(rate)
                        t.setPitch(pitch)
                        t.speak(text, TextToSpeech.QUEUE_FLUSH, null, "asfar-tts")
                    } catch (_: Exception) {}
                    if (!answered) { answered = true; result.success(null) }
                }, { if (!answered) { answered = true; result.success(null) } })
            }
            "stop" -> {
                try { tts?.stop() } catch (_: Exception) {}
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}
