import 'package:flutter_test/flutter_test.dart';
import 'package:asfar/core/update_check.dart';

void main() {
  test('offers the window once per release', () {
    expect(shouldOfferUpdate('v0.12.1', ''), isTrue);
    expect(shouldOfferUpdate('v0.12.1', 'v0.12.0'), isTrue);
    expect(shouldOfferUpdate('v0.12.1', 'v0.12.1'), isFalse);
    expect(shouldOfferUpdate('', ''), isFalse);
  });
  test('isNewer compares three numbers', () {
    expect(isNewer('v0.12.1', '0.12.0'), isTrue);
    expect(isNewer('v0.12.0', '0.12.0'), isFalse);
  });
}
