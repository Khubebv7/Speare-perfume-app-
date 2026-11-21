import 'package:flutter_test/flutter_test.dart';
import 'package:speare/profile.dart';

void main() {
  test('username rule matches the database constraint', () {
    expect(validateUsername(''), isNull);
    expect(validateUsername('khubeb_7'), isNull);
    expect(validateUsername('ab'), isNotNull);
    expect(validateUsername('Has Caps'), isNotNull);
    expect(validateUsername('a' * 31), isNotNull);
  });
}
