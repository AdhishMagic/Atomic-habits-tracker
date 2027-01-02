package com.atomichabit.preview.atomic_habit

import android.Manifest
import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * A fresh system recognizer for each foreground call turn. Separate from the
 * speech_to_text singleton used by normal chat. Late callbacks are associated
 * with their original session and ignored after cancellation.
 */
class CallSpeechRecognizer(
    private val activity: Activity,
    messenger: BinaryMessenger
) {
    private val channel = MethodChannel(messenger, "atomic_habit/call_speech")
    private var recognizer: SpeechRecognizer? = null
    private var session: Long? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val id = call.argument<Number>("session")?.toLong()
                    if (id == null) {
                        result.error("invalid_session", "Missing speech session", null)
                    } else {
                        start(id, call.argument<String>("locale"), result)
                    }
                }
                "stop" -> {
                    val id = call.argument<Number>("session")?.toLong()
                    if (id == null || session == id) stopAll()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun event(id: Long, kind: String, text: String? = null, code: String? = null) {
        channel.invokeMethod("event", mapOf("session" to id, "kind" to kind, "text" to text, "code" to code))
    }

    private fun locked(): Boolean =
        (activity.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked

    private fun start(id: Long, locale: String?, result: MethodChannel.Result) {
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            result.error("error_permission", "Microphone permission is required", null)
            return
        }
        if (activity.isFinishing || locked() || !activity.hasWindowFocus()) {
            result.error("error_not_foreground", "Open and unlock the app to speak", null)
            return
        }
        if (!SpeechRecognizer.isRecognitionAvailable(activity)) {
            result.error("error_service_unavailable", "No system speech recognition service", null)
            return
        }
        stopAll()
        try {
            val engine = SpeechRecognizer.createSpeechRecognizer(activity)
            recognizer = engine
            session = id
            fun current() = session == id && recognizer === engine
            fun transcript(bundle: Bundle?): String =
                bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    ?.firstOrNull()?.trim().orEmpty()
            engine.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {
                    if (current()) event(id, "listening")
                }
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {
                    if (current()) event(id, "processing")
                }
                override fun onPartialResults(partialResults: Bundle?) {
                    if (current()) event(id, "partial", transcript(partialResults))
                }
                override fun onResults(results: Bundle?) {
                    if (!current()) return
                    val text = transcript(results)
                    finish(engine)
                    event(id, "final", text)
                }
                override fun onError(error: Int) {
                    if (!current()) return
                    finish(engine)
                    event(id, "error", code = when(error) {
                        SpeechRecognizer.ERROR_CLIENT -> "error_client"
                        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "error_busy"
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "error_permission"
                        SpeechRecognizer.ERROR_NO_MATCH -> "error_no_match"
                        SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "error_speech_timeout"
                        SpeechRecognizer.ERROR_AUDIO -> "error_audio_error"
                        SpeechRecognizer.ERROR_NETWORK -> "error_network"
                        SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "error_network_timeout"
                        SpeechRecognizer.ERROR_SERVER -> "error_server"
                        else -> "error_$error"
                    })
                }
                override fun onEvent(eventType: Int, params: Bundle?) {}
            })
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                if (!locale.isNullOrBlank()) putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale)
            }
            engine.startListening(intent)
            result.success(true)
        } catch (error: Exception) {
            stopAll()
            result.error("error_client", error.message ?: "Speech recognizer could not start", null)
        }
    }

    // Invalidate the token before destroy/cancel, which can itself emit errors.
    private fun finish(engine: SpeechRecognizer) {
        session = null
        recognizer = null
        runCatching { engine.destroy() }
    }

    fun stopAll() {
        val engine = recognizer
        session = null
        recognizer = null
        if (engine != null) {
            runCatching { engine.cancel() }
            runCatching { engine.destroy() }
        }
    }

    fun dispose() {
        stopAll()
        channel.setMethodCallHandler(null)
    }
}
