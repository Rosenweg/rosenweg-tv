package ch.rosenweg4303.tv

import android.app.UiModeManager
import android.content.pm.PackageManager
import android.content.res.Configuration
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Laeuft die App auf einem Fernseher (Google TV, Android TV)? Dann gross und fuer das Steuerkreuz.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ch.rosenweg4303.tv/geraet").setMethodCallHandler { call, result ->
            when (call.method) {
                "istFernseher" -> {
                    val ui = getSystemService(UI_MODE_SERVICE) as? UiModeManager
                    val tv = ui?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION ||
                        packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
                    result.success(tv)
                }
                else -> result.notImplemented()
            }
        }
    }
}
