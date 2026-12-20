import 'package:flutter_tts/flutter_tts.dart';

/// আরবি অক্ষরের জন্য Uthmani-স্টাইল ফন্ট (assets/fonts/Amiri-*.ttf)।
const kArabicFont = 'Amiri';

/// অক্ষর/শব্দের উচ্চারণ শোনানো (ডিভাইসে বাংলা TTS voice থাকলে)।
Future<void> speakPron(String text) async {
  try {
    final tts = FlutterTts();
    await tts.setLanguage('bn-BD');
    await tts.setSpeechRate(0.45);
    await tts.speak(text);
  } catch (_) {}
}

/// আরবি লেখা আরবি কণ্ঠে শোনানো; না থাকলে বাংলা উচ্চারণে fallback।
Future<void> speakArabic(String arabic, {String fallback = ''}) async {
  try {
    final tts = FlutterTts();
    final ok = await tts.setLanguage('ar-SA');
    await tts.setSpeechRate(0.4);
    if (ok == 1 || ok == true) {
      await tts.speak(arabic);
    } else if (fallback.isNotEmpty) {
      await speakPron(fallback);
    }
  } catch (_) {
    if (fallback.isNotEmpty) await speakPron(fallback);
  }
}
