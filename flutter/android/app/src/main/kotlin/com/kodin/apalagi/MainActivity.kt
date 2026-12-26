package com.kodin.apalagi

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.kodin.apalagi/widget")
            .setMethodCallHandler { call, result ->
                if (call.method == "setTodos") {
                    TodoWidget.setTodos(this, call.arguments<List<Map<String, Any?>>>().orEmpty())
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }
}
