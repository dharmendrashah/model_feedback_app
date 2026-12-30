# ONNX Runtime looks its Java classes up by name from native code, so R8 must keep them.
-keep class ai.onnxruntime.** { *; }
-keep class ai.onnxruntime.flutter.** { *; }
-dontwarn ai.onnxruntime.**
