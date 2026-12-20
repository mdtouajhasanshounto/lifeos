import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/phonex/phonex_widget_data.dart';

void main() {
  test('মোট হিসাব, সাজানো, systemui বাদ', () {
    final data = PhonexWidgetData.fromUsage(
      {
        'com.facebook.katana': 80,
        'com.google.android.youtube': 55,
        'com.lifeos.lifeos': 40,
        'com.android.chrome': 25,
        'com.example.small': 5,
        'com.android.systemui': 999,
      },
      {
        'com.facebook.katana': 'Facebook',
        'com.google.android.youtube': 'YouTube',
        'com.lifeos.lifeos': 'LifeOS',
        'com.android.chrome': 'Chrome',
      },
      screenOnMinutes: 300,
      yesterdayMinutes: 245,
    );
    // মোট = screen-on, অ্যাপের যোগফল (২০৫) নয়।
    expect(data.totalMinutes, 300);
    expect(data.screenOnMinutes, 300);
    expect(data.rows.map((r) => r.label), [
      'Facebook',
      'YouTube',
      'LifeOS',
      'Chrome',
    ]);
    expect(data.visibleRows(large: true).length, 4);
    expect(data.visibleRows(large: false).length, 3);
    expect(data.totalText, '৫ঘণ্টা ০মিনিট');
    expect(data.compareText, 'গতকালের চেয়ে ৫৫ মিনিট বেশি');
  });

  test('অ্যাপের যোগফল screen-on ছাড়ালে অনুপাতে কমে, মোট বেশি নয়', () {
    // split-screen/PiP-তে দুই অ্যাপ একসঙ্গে foreground হলে এমন হয়।
    final data = PhonexWidgetData.fromUsage(
      {'a': 400, 'b': 200},
      const {'a': 'A', 'b': 'B'},
      screenOnMinutes: 300,
      yesterdayMinutes: 0,
    );
    expect(data.totalMinutes, 300);
    // a আগে screen-on-এ (৩০০) সীমাবদ্ধ, তারপর অনুপাতে: ৩০০:২০০ → ১৮০:১২০
    expect(data.rows.map((r) => r.minutes), [180, 120]);
    expect(
      data.rows.fold(0, (s, r) => s + r.minutes),
      lessThanOrEqualTo(data.screenOnMinutes),
    );
  });

  test('গতকাল না থাকলে তুলনা নেই', () {
    final data = PhonexWidgetData.fromUsage(
      {'a': 10},
      const {},
      screenOnMinutes: 60,
      yesterdayMinutes: 0,
    );
    expect(data.compareText, isNull);
    expect(PhonexWidgetData.formatShort(80), '১ঘণ্টা ২০মি');
    expect(PhonexWidgetData.formatShort(25), '২৫মি');
  });

  test('theme অনুযায়ী রং বাছাই', () {
    expect(phonexWidgetColors('glass').bg, const Color(0xFFF2FBF7));
    expect(phonexWidgetColors('dark').text, Colors.white);
    final nb = phonexWidgetColors(
      'notebook',
      paper: const Color(0xFFFFF8E1),
      ink: const Color(0xFF222222),
    );
    expect(nb.bg, const Color(0xFFFFF8E1));
    expect(nb.text, const Color(0xFF222222));
  });
}
