import 'package:flutter_test/flutter_test.dart';
import 'package:lifeos/services/user_name.dart';

void main() {
  test('নাম না থাকলে সাধারণ শুভেচ্ছা', () {
    expect(UserName.greeting(''), 'আসসালামু আলাইকুম');
    expect(UserName.greeting('  '), 'আসসালামু আলাইকুম');
  });
  test('নাম থাকলে নামসহ', () {
    expect(UserName.greeting('রহিম'), 'আসসালামু আলাইকুম, রহিম');
  });
}
