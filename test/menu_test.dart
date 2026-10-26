import 'package:flutter_test/flutter_test.dart';
import 'package:nidustime_saas_app/core/nav/menu.dart';

void main() {
  test('menu covers every employee feature with unique routes', () {
    final paths = allMenuItems.map((e) => e.path).toList();
    expect(paths.toSet().length, paths.length);
    expect(allMenuItems.length, 28);
    expect(menuTree.firstWhere((g) => g.title == 'Attendance & Time').items.length, 8);
  });
}
