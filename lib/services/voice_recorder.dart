import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// নিজের উচ্চারণ record করে শোনা (native MediaRecorder channel)।
class VoiceRecorder {
  static const _ch = MethodChannel('lifeos/voice');

  static Future<bool> start() async {
    final status = await Permission.microphone.request();
    if (!status.isGranted) return false;
    try {
      return await _ch.invokeMethod<bool>('startRecord') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> stop() async {
    try {
      return await _ch.invokeMethod<bool>('stopRecord') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> play() async {
    try {
      return await _ch.invokeMethod<bool>('playRecord') ?? false;
    } catch (_) {
      return false;
    }
  }
}
