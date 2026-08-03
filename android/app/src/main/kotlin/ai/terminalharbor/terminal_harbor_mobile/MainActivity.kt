package ai.terminalharbor.terminal_harbor_mobile

import android.content.Context
import android.view.KeyEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private lateinit var textScaleChannel: MethodChannel
    private var textScale = DEFAULT_TEXT_SCALE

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

    companion object {
        private const val TEXT_SCALE_CHANNEL = "ai.terminalharbor/text_scale"
        private const val PREFERENCES_NAME = "terminal_harbor_display"
        private const val TEXT_SCALE_KEY = "text_scale"
        private const val DEFAULT_TEXT_SCALE = 1.0f
        private const val MIN_TEXT_SCALE = 0.8f
        private const val MAX_TEXT_SCALE = 1.6f
    }
}
