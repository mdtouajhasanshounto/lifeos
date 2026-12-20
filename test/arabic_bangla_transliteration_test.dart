import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/services/arabic_bangla_transliteration.dart';

void main() {
  String read(String arabic) => ArabicBanglaTransliteration.convert(arabic);

  test('পরিচিত বাক্য: বিসমিল্লাহ', () {
    expect(
      read('بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ'),
      'বিস্‌মিল্লাহির-রাহ্‌মানির-রাহীমি',
    );
  });

  test('নিয়তের হাদিসের শুরু: শাদ্দা, আল-, বিন-নিয়্যাতি', () {
    expect(
      read('إِنَّمَا الْأَعْمَالُ بِالنِّيَّاتِ'),
      'ইন্‌নামাল-আ’মালু বিন-নিয়্যাতি',
    );
  });

  test('সূর্য ও চন্দ্র অক্ষরে আল-', () {
    expect(read('الشَّمْسُ'), 'আশ-শাম্‌সু');
    expect(read('الْقَمَرُ'), 'আল-কামারু');
    expect(read('وَالشَّمْسِ'), 'ওয়াশ-শাম্‌সি');
    expect(read('لِلْقَمَرِ'), 'লিল-কামারি');
  });

  test('দীর্ঘ স্বর, দ্বিস্বর, তানভীন', () {
    expect(read('كِتَابٌ'), 'কিতাবুন');
    expect(read('نُورٌ'), 'নূরুন');
    expect(read('دِينٌ'), 'দীনুন');
    expect(read('خَيْرٌ'), 'খাইরুন');
    expect(read('يَوْمٌ'), 'ইয়াউমুন');
  });

  test('আল্লাহর রূপ ও তা মারবুতা', () {
    expect(read('اللَّهُ أَكْبَرُ'), 'আল্লাহু আক্‌বারু');
    expect(read('مَدْرَسَةٌ'), 'মাদ্‌রাসাতুন');
    expect(read('مَدْرَسَة'), 'মাদ্‌রাসাহ');
  });

  test('খালি ও অ-আরবি লেখা', () {
    expect(read(''), '');
    expect(read('123'), '123');
  });
}
