import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// আরবি অক্ষরের জন্য Uthmani-স্টাইল ফন্ট (assets/fonts/Amiri-*.ttf)।
const kArabicFont = 'Amiri';

/// একটাই TTS instance পুরো অ্যাপে — আগে প্রতিবার নতুন FlutterTts
/// তৈরি হতো, তাই চালু voice বন্ধ করার কোনো উপায় ছিল না
/// (হাদিস শুনতে গিয়ে বন্ধ করা যেত না)।
class ArabicTts {
  ArabicTts._();

  static final FlutterTts _tts = FlutterTts();
  static bool _handlersSet = false;

  /// এখন কোন item-এর voice চলছে (id), না চললে null।
  /// বোতাম এটা শুনে 🔊 ↔ ⏹ বদলায়।
  static final ValueNotifier<String?> speakingId = ValueNotifier(null);

  static void _ensureHandlers() {
    if (_handlersSet) return;
    _handlersSet = true;
    _tts.setCompletionHandler(() => speakingId.value = null);
    _tts.setCancelHandler(() => speakingId.value = null);
    _tts.setErrorHandler((_) => speakingId.value = null);
  }

  /// চালু voice সঙ্গে সঙ্গে বন্ধ।
  static Future<void> stop() async {
    speakingId.value = null;
    try {
      await _tts.stop();
    } catch (_) {}
  }

  /// একই item আবার চাপলে বন্ধ, অন্য item চাপলে আগেরটা বন্ধ
  /// হয়ে নতুনটা শুরু।
  static Future<void> toggle(
    String id,
    String arabic, {
    String fallback = '',
  }) async {
    if (speakingId.value == id) {
      await stop();
      return;
    }
    await speak(id, arabic, fallback: fallback);
  }

  static Future<void> speak(
    String id,
    String arabic, {
    String fallback = '',
  }) async {
    _ensureHandlers();
    await stop();
    speakingId.value = id;
    try {
      final ok = await _tts.setLanguage('ar-SA');
      await _tts.setSpeechRate(0.4);
      if (ok == 1 || ok == true) {
        await _tts.speak(arabic);
      } else if (fallback.isNotEmpty) {
        await _tts.setLanguage('bn-BD');
        await _tts.setSpeechRate(0.45);
        await _tts.speak(fallback);
      } else {
        speakingId.value = null;
      }
    } catch (_) {
      if (fallback.isNotEmpty && speakingId.value == id) {
        try {
          await _tts.setLanguage('bn-BD');
          await _tts.setSpeechRate(0.45);
          await _tts.speak(fallback);
          return;
        } catch (_) {}
      }
      if (speakingId.value == id) speakingId.value = null;
    }
  }

  static Future<void> speakPronunciation(String text) async {
    _ensureHandlers();
    await stop();
    speakingId.value = 'pron:$text';
    try {
      await _tts.setLanguage('bn-BD');
      await _tts.setSpeechRate(0.45);
      await _tts.speak(text);
    } catch (_) {
      speakingId.value = null;
    }
  }
}

/// অক্ষর/শব্দের উচ্চারণ শোনানো (ডিভাইসে বাংলা TTS voice থাকলে)।
Future<void> speakPron(String text) => ArabicTts.speakPronunciation(text);

/// আরবি লেখা আরবি কণ্ঠে শোনানো; না থাকলে বাংলা উচ্চারণে fallback।
/// একই লেখা আবার ডাকলে বন্ধ হয়ে যায় (toggle)।
Future<void> speakArabic(String arabic, {String fallback = ''}) =>
    ArabicTts.toggle('ar:$arabic', arabic, fallback: fallback);

/// চালু voice বন্ধ করা।
Future<void> stopSpeaking() => ArabicTts.stop();
