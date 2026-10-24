import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/api/json.dart';

void main() {
  test('unwrap strips envelope and tolerates raw maps', () {
    expect(unwrap({'status': 'success', 'data': {'a': 1}}), {'a': 1});
    expect(unwrap({'a': 1}), {'a': 1});
  });
  test('safe casts', () {
    expect(asInt('7'), 7);
    expect(asInt(null), 0);
    expect(asDouble('2.5'), 2.5);
    expect(asList(null), isEmpty);
    expect(fmtMinutes(125), '2h 05m');
  });
}
