import 'dart:async';

import 'package:flutter/services.dart';

class CaptureBridgeService {
  static final CaptureBridgeService _instance = CaptureBridgeService._internal();
  factory CaptureBridgeService() => _instance;
  CaptureBridgeService._internal();

  static const MethodChannel _method = MethodChannel('com.example.answer_assistant/capture');
  static const EventChannel _event = EventChannel('com.example.answer_assistant/capture_stream');
  static const EventChannel _logEvent = EventChannel('com.example.answer_assistant/log');

  Stream<String>? _captureStream;
  Stream<LogEntry>? _logStream;

  Future<bool> hasOverlayPermission() async {
    final result = await _method.invokeMethod<bool>('checkOverlayPermission');
    return result ?? false;
  }

  Future<void> requestOverlayPermission() async {
    await _method.invokeMethod('requestOverlayPermission');
  }

  Future<bool> startCapture() async {
    final result = await _method.invokeMethod<bool>('startCapture');
    return result ?? false;
  }

  Future<void> stopCapture() async {
    await _method.invokeMethod('stopCapture');
  }

  Future<String> getCrashLog() async {
    final result = await _method.invokeMethod<String>('getCrashLog');
    return result ?? '';
  }

  Future<String> getLastLog() async {
    final result = await _method.invokeMethod<String>('getLastLog');
    return result ?? '';
  }

  Future<void> clearCrashLog() async {
    await _method.invokeMethod('clearCrashLog');
  }

  Future<void> updateResultOverlay({
    String? recognizedText,
    List<String> answers = const [],
    String? status,
  }) async {
    await _method.invokeMethod('updateResultOverlay', {
      'recognizedText': recognizedText,
      'answers': answers,
      'status': status,
    });
  }

  Stream<String> get captureStream {
    _captureStream ??= _event.receiveBroadcastStream().map((data) => data as String);
    return _captureStream!;
  }

  Stream<LogEntry> get logStream {
    _logStream ??= _logEvent.receiveBroadcastStream().map((data) {
      final parts = (data as String).split('|');
      if (parts.length >= 3) {
        return LogEntry(
          level: parts[0],
          tag: parts[1],
          message: parts.sublist(2).join('|'),
        );
      }
      return LogEntry(level: 'I', tag: '?', message: data);
    });
    return _logStream!;
  }
}

class LogEntry {
  final String level;
  final String tag;
  final String message;
  final DateTime time;

  LogEntry({
    required this.level,
    required this.tag,
    required this.message,
  }) : time = DateTime.now();

  String get timeStr {
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}.'
        '${time.millisecond.toString().padLeft(3, '0')}';
  }
}
