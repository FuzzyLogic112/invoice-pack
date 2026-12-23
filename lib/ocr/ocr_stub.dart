import 'dart:typed_data';

/// 非移动端占位：OCR 引擎仅 Android/iOS 可用。
Future<String?> recognizeImageText(Uint8List bytes, String fileName) async =>
    null;

bool get ocrSupported => false;
