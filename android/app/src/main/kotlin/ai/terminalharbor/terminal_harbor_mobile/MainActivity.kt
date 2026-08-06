package ai.terminalharbor.terminal_harbor_mobile

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private lateinit var textScaleChannel: MethodChannel
    private lateinit var speechChannel: MethodChannel
    private var textScale = DEFAULT_TEXT_SCALE
    private var speechRecognizer: SpeechRecognizer? = null
    private var pendingSpeechResult: MethodChannel.Result? = null
    private var pendingPermissionSpeech: PendingSpeech? = null

    private data class PendingSpeech(
        val hints: List<String>,
        val languageTag: String,
        val result: MethodChannel.Result,
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        textScale = getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)
            .getFloat(TEXT_SCALE_KEY, DEFAULT_TEXT_SCALE)
            .coerceIn(MIN_TEXT_SCALE, MAX_TEXT_SCALE)
        textScaleChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            TEXT_SCALE_CHANNEL,
        )
        textScaleChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getTextScale" -> result.success(textScale.toDouble())
                else -> result.notImplemented()
            }
        }
        speechChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SPEECH_CHANNEL,
        )
        speechChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startListening" -> {
                    val arguments = call.arguments as? Map<*, *>
                    val hints = (arguments?.get("hints") as? List<*>)
                        ?.filterIsInstance<String>()
                        ?.filter { it.isNotBlank() }
                        ?.take(MAX_SPEECH_HINTS)
                        ?: emptyList()
                    val languageTag = arguments?.get("languageTag") as? String
                        ?: Locale.getDefault().toLanguageTag()
                    requestSpeechRecognition(hints, languageTag, result)
                }
                "stopListening" -> {
                    speechRecognizer?.stopListening()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun requestSpeechRecognition(
        hints: List<String>,
        languageTag: String,
        result: MethodChannel.Result,
    ) {
        if (pendingSpeechResult != null || pendingPermissionSpeech != null) {
            result.error("speech_busy", "Speech recognition is already active", null)
            return
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            checkSelfPermission(Manifest.permission.RECORD_AUDIO) !=
                PackageManager.PERMISSION_GRANTED
        ) {
            pendingPermissionSpeech = PendingSpeech(hints, languageTag, result)
            requestPermissions(
                arrayOf(Manifest.permission.RECORD_AUDIO),
                RECORD_AUDIO_REQUEST_CODE,
            )
            return
        }
        startSpeechRecognition(hints, languageTag, result)
    }

    private fun startSpeechRecognition(
        hints: List<String>,
        languageTag: String,
        result: MethodChannel.Result,
    ) {
        if (!SpeechRecognizer.isRecognitionAvailable(this)) {
            result.error("speech_unavailable", "Speech recognition is unavailable", null)
            return
        }
        pendingSpeechResult = result
        speechRecognizer = try {
            // Use the recognition service selected in Android settings. Some devices
            // report that on-device recognition exists even when the requested
            // language pack is unavailable, which otherwise fails without falling
            // back to the fully configured system service.
            SpeechRecognizer.createSpeechRecognizer(this)
        } catch (error: RuntimeException) {
            pendingSpeechResult = null
            result.error(
                "speech_start_failed",
                error.message ?: "Could not create speech recognizer",
                null,
            )
            return
        }
        speechRecognizer?.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) = Unit
            override fun onBeginningOfSpeech() = Unit
            override fun onRmsChanged(rmsdB: Float) = Unit
            override fun onBufferReceived(buffer: ByteArray?) = Unit
            override fun onEndOfSpeech() = Unit
            override fun onPartialResults(partialResults: Bundle?) = Unit
            override fun onEvent(eventType: Int, params: Bundle?) = Unit

            override fun onError(error: Int) {
                finishSpeechError(error)
            }

            override fun onResults(results: Bundle?) {
                val alternatives = results
                    ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    ?.filter { it.isNotBlank() }
                    ?: emptyList()
                if (alternatives.isEmpty()) {
                    finishSpeechError(SpeechRecognizer.ERROR_NO_MATCH)
                    return
                }
                val confidences = results
                    ?.getFloatArray(SpeechRecognizer.CONFIDENCE_SCORES)
                    ?.map { it.toDouble() }
                    ?: emptyList()
                val response = mapOf(
                    "transcript" to alternatives.first(),
                    "alternatives" to alternatives,
                    "confidences" to confidences,
                )
                pendingSpeechResult?.success(response)
                clearSpeechRecognizer()
            }
        })

        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
            )
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, languageTag)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val allowedLanguages = linkedSetOf(
                    languageTag,
                    JAPANESE_LANGUAGE_TAG,
                    ENGLISH_LANGUAGE_TAG,
                ).toCollection(ArrayList())
                putExtra(
                    RecognizerIntent.EXTRA_ENABLE_LANGUAGE_SWITCH,
                    RecognizerIntent.LANGUAGE_SWITCH_BALANCED,
                )
                putStringArrayListExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_SWITCH_ALLOWED_LANGUAGES,
                    allowedLanguages,
                )
                putExtra(RecognizerIntent.EXTRA_ENABLE_LANGUAGE_DETECTION, true)
                putStringArrayListExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_DETECTION_ALLOWED_LANGUAGES,
                    allowedLanguages,
                )
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && hints.isNotEmpty()) {
                putStringArrayListExtra(
                    RecognizerIntent.EXTRA_BIASING_STRINGS,
                    ArrayList(hints),
                )
            }
        }
        try {
            speechRecognizer?.startListening(intent)
        } catch (error: RuntimeException) {
            pendingSpeechResult?.error(
                "speech_start_failed",
                error.message ?: "Could not start speech recognition",
                null,
            )
            clearSpeechRecognizer()
        }
    }

    private fun finishSpeechError(error: Int) {
        val message = when (error) {
            SpeechRecognizer.ERROR_AUDIO -> "Audio recording failed"
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS ->
                "Microphone permission is required"
            SpeechRecognizer.ERROR_NETWORK,
            SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "Speech recognition network error"
            SpeechRecognizer.ERROR_NO_MATCH -> "No speech was recognized"
            SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "Speech recognizer is busy"
            SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "No speech was heard"
            SpeechRecognizer.ERROR_SERVER -> "Speech recognition service error"
            SpeechRecognizer.ERROR_CLIENT -> "Speech recognition request was rejected"
            SpeechRecognizer.ERROR_TOO_MANY_REQUESTS ->
                "Too many speech recognition requests"
            SpeechRecognizer.ERROR_SERVER_DISCONNECTED ->
                "Speech recognition service disconnected"
            SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED ->
                "The selected language is not supported"
            SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE ->
                "The selected language is not installed"
            SpeechRecognizer.ERROR_CANNOT_CHECK_SUPPORT ->
                "Could not check speech recognition support"
            else -> "Speech recognition failed"
        }
        Log.e(LOG_TAG, "$message (error $error)")
        pendingSpeechResult?.error("speech_error_$error", "$message (error $error)", null)
        clearSpeechRecognizer()
    }

    private fun clearSpeechRecognizer() {
        speechRecognizer?.destroy()
        speechRecognizer = null
        pendingSpeechResult = null
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != RECORD_AUDIO_REQUEST_CODE) return
        val pending = pendingPermissionSpeech ?: return
        pendingPermissionSpeech = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            startSpeechRecognition(pending.hints, pending.languageTag, pending.result)
        } else {
            pending.result.error(
                "microphone_permission_denied",
                "Microphone permission is required",
                null,
            )
        }
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val direction = when (event.keyCode) {
            KeyEvent.KEYCODE_VOLUME_UP -> 1
            KeyEvent.KEYCODE_VOLUME_DOWN -> -1
            else -> return super.dispatchKeyEvent(event)
        }
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
            val tenths = (textScale * 10).roundToInt() + direction
            textScale = (tenths / 10f).coerceIn(MIN_TEXT_SCALE, MAX_TEXT_SCALE)
            getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)
                .edit()
                .putFloat(TEXT_SCALE_KEY, textScale)
                .apply()
            if (::textScaleChannel.isInitialized) {
                textScaleChannel.invokeMethod("textScaleChanged", textScale.toDouble())
            }
        }
        // Consume both down and up so Android does not also change media volume.
        return true
    }

    override fun onDestroy() {
        speechRecognizer?.cancel()
        clearSpeechRecognizer()
        super.onDestroy()
    }

    companion object {
        private const val TEXT_SCALE_CHANNEL = "ai.terminalharbor/text_scale"
        private const val PREFERENCES_NAME = "terminal_harbor_display"
        private const val TEXT_SCALE_KEY = "text_scale"
        private const val DEFAULT_TEXT_SCALE = 1.0f
        private const val MIN_TEXT_SCALE = 0.8f
        private const val MAX_TEXT_SCALE = 1.6f
        private const val SPEECH_CHANNEL = "ai.terminalharbor/speech"
        private const val RECORD_AUDIO_REQUEST_CODE = 7012
        private const val MAX_SPEECH_HINTS = 96
        private const val LOG_TAG = "TerminalHarborSpeech"
        private const val JAPANESE_LANGUAGE_TAG = "ja-JP"
        private const val ENGLISH_LANGUAGE_TAG = "en-US"
    }
}
