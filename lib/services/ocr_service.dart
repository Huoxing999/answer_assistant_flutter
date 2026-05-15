import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class OcrService {
  static final OcrService _instance = OcrService._internal();
  factory OcrService() => _instance;
  OcrService._internal();

  late final TextRecognizer _recognizer;
  bool _isInitialized = false;

  bool get isInitialized => _isInitialized;

  Future<void> initialize() async {
    if (_isInitialized) return;
    _recognizer = TextRecognizer(script: TextRecognitionScript.chinese);
    _isInitialized = true;
  }

  Future<String> recognizeFromFile(String imagePath) async {
    if (!_isInitialized) await initialize();
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognized = await _recognizer.processImage(inputImage);
    return recognized.text.trim();
  }

  Future<String> recognizeFromBytes(Uint8List imageBytes, int width, int height) async {
    if (!_isInitialized) await initialize();
    final inputImage = InputImage.fromBytes(
      bytes: imageBytes,
      metadata: InputImageMetadata(
        size: Size(width.toDouble(), height.toDouble()),
        rotation: InputImageRotation.rotation0deg,
        format: InputImageFormat.nv21,
        bytesPerRow: width * 4,
      ),
    );
    final recognized = await _recognizer.processImage(inputImage);
    return recognized.text.trim();
  }

  void dispose() {
    if (_isInitialized) {
      _recognizer.close();
      _isInitialized = false;
    }
  }
}
