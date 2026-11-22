import 'package:flutter_test/flutter_test.dart';
import 'package:speare/social.dart';

void main() {
  test('timeAgo buckets', () {
    final now = DateTime(2026, 11, 22, 12);
    expect(timeAgo(now.subtract(const Duration(seconds: 20)), now), 'now');
    expect(timeAgo(now.subtract(const Duration(minutes: 5)), now), '5m');
    expect(timeAgo(now.subtract(const Duration(hours: 3)), now), '3h');
    expect(timeAgo(now.subtract(const Duration(days: 2)), now), '2d');
    expect(timeAgo(DateTime(2026, 1, 5), now), '5/1/2026');
  });

  test('cleanQuery strips PostgREST filter syntax', () {
    expect(cleanQuery('Alice_99'), 'alice_99');
    expect(cleanQuery('a,b.or(id.eq.1)%'), 'aborideq1');
    expect(cleanQuery('  '), '');
  });
}
