package com.sobh.tasbeeh

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tasbeeh/adhan")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "schedule" -> {
                            AdhanScheduler.schedule(
                                applicationContext,
                                call.argument<Int>("id")!!,
                                call.argument<Int>("hour")!!,
                                call.argument<Int>("minute")!!,
                                call.argument<String>("sound")!!,
                                call.argument<String>("title") ?: "",
                                call.argument<String>("body") ?: ""
                            )
                            result.success(true)
                        }
                        "cancel" -> {
                            AdhanScheduler.cancel(applicationContext, call.argument<Int>("id")!!)
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("adhan", e.toString(), null)
                }
            }
    }
}
