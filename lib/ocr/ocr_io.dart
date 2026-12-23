import 'dart:io';
import 'dart:typed_data';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';

/// 本地离线 OCR（ML Kit 中文模型，跑在设备上，不联网、不上传）。
Future<String?> recognizeImageText(Uint8List bytes, String fileName) async {
  if (!Platform.isAndroid && !Platform.isIOS) return null;
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/ocr_$fileName');
  await file.writeAsBytes(bytes, flush: true);
  final recognizer =
      TextRecognizer(script: TextRecognitionScript.chinese);
  try {
    final result =
        await recognizer.processImage(InputImage.fromFile(file));
    return result.text;
  } finally {
    await recognizer.close();
  }
}

bool get ocrSupported => Platform.isAndroid || Platform.isIOS;
