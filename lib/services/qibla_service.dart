import 'dart:math' as math;

import 'package:flutter/services.dart';

/// কিবলা হিসাব — কাবার দিক (bearing) ও দূরত্ব, আর ফোনের কম্পাস
/// sensor থেকে heading পাওয়ার channel।
///
/// Bearing হলো সত্যিকারের উত্তর (true north) থেকে ঘড়ির কাঁটার দিকে
/// ডিগ্রি — কম্পাসের heading-এর সঙ্গে সরাসরি মেলানো যায়।
abstract final class QiblaService {
  /// কাবা, মসজিদুল হারাম, মক্কা।
  static const kaabaLat = 21.422487;
  static const kaabaLng = 39.826206;

  static const _compassChannel = EventChannel('lifeos/compass');

  static double _rad(double deg) => deg * math.pi / 180;

  /// (lat,lng) থেকে কাবার প্রাথমিক bearing, ০–৩৬০ ডিগ্রি।
  static double bearingToKaaba(double lat, double lng) {
    final phi1 = _rad(lat);
    final phi2 = _rad(kaabaLat);
    final dLambda = _rad(kaabaLng - lng);
    final y = math.sin(dLambda) * math.cos(phi2);
    final x = math.cos(phi1) * math.sin(phi2) -
        math.sin(phi1) * math.cos(phi2) * math.cos(dLambda);
    final deg = math.atan2(y, x) * 180 / math.pi;
    return (deg + 360) % 360;
  }

  /// (lat,lng) থেকে কাবার মহাবৃত্ত দূরত্ব, কিলোমিটার।
  static double distanceToKaabaKm(double lat, double lng) {
    const earthKm = 6371.0;
    final dPhi = _rad(kaabaLat - lat);
    final dLambda = _rad(kaabaLng - lng);
    final a = math.sin(dPhi / 2) * math.sin(dPhi / 2) +
        math.cos(_rad(lat)) *
            math.cos(_rad(kaabaLat)) *
            math.sin(dLambda / 2) *
            math.sin(dLambda / 2);
    return earthKm * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  /// দুই দিকের সবচেয়ে ছোট কোণ-পার্থক্য, −১৮০..১৮০।
  /// ধনাত্মক মানে [to] হলো [from]-এর ডানদিকে (ঘড়ির কাঁটার দিকে)।
  static double angleDiff(double from, double to) {
    var d = (to - from) % 360;
    if (d > 180) d -= 360;
    if (d < -180) d += 360;
    return d;
  }

  /// কম্পাসের ঝাঁকুনি কমাতে low-pass smoothing — ৩৫৯° থেকে ১°-তে
  /// যাওয়ার সময় উল্টো দিকে ঘুরবে না, ছোট পথেই যাবে।
  static double smoothHeading(double current, double target, double alpha) {
    final diff = angleDiff(current, target);
    return (current + diff * alpha) % 360;
  }

  /// ফোনের heading stream। প্রতিটা event:
  /// `{heading: ডিগ্রি|null, accuracy: 0..3, sensor: bool}`।
  /// Sensor না থাকলে একটা event-এই `sensor: false` আসে।
  static Stream<Map<String, dynamic>> headingStream() {
    return _compassChannel.receiveBroadcastStream().map(
          (e) => Map<String, dynamic>.from(e as Map),
        );
  }
}
