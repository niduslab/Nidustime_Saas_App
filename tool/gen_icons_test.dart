// Regenerates every launcher / web icon from the site logo (assets/images/nt-logo-3.svg):
//
//   flutter test tool/gen_icons_test.dart
//
// Android and web icons are the logo on a white circle with a thin indigo ring
// (the look of the website navbar logo, round). iOS icons must be opaque squares
// (the system rounds them), and maskable web icons are full-bleed with padding.
// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

const _ring = ui.Color(0xFFA5B4FC);

Future<void> _write(String path, List<int> bytes) async {
  final f = File(path);
  await f.parent.create(recursive: true);
  await f.writeAsBytes(bytes);
}

Future<List<int>> _render(PictureInfo logo, int px, {required String shape}) async {
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  final size = px.toDouble();
  final rect = ui.Rect.fromLTWH(0, 0, size, size);
  final white = ui.Paint()..color = const ui.Color(0xFFFFFFFF);

  if (shape == 'circle') {
    final r = size / 2;
    c.drawCircle(ui.Offset(r, r), r, white);
    c.save();
    c.clipPath(ui.Path()..addOval(rect));
    c.scale(size / logo.size.width);
    c.drawPicture(logo.picture);
    c.restore();
    c.drawCircle(ui.Offset(r, r), r - size * 0.018, ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = size * 0.036
      ..color = _ring);
  } else {
    // square / maskable: opaque white, logo inset so a circular or squircle mask never crops it.
    c.drawRect(rect, white);
    final inset = shape == 'maskable' ? 0.16 : 0.0;
    c.save();
    c.translate(size * inset, size * inset);
    c.scale(size * (1 - 2 * inset) / logo.size.width);
    c.drawPicture(logo.picture);
    c.restore();
  }

  final img = await rec.endRecording().toImage(px, px);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  testWidgets('generate icons', (t) async {
    await t.runAsync(() async {
      final svg = await File('assets/images/nt-logo-3.svg').readAsString();
      final logo = await vg.loadPicture(SvgStringLoader(svg), null);

      // Android launcher icons (legacy mipmaps; round + normal share the circle).
      const densities = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192};
      for (final e in densities.entries) {
        final png = await _render(logo, e.value, shape: 'circle');
        await _write('android/app/src/main/res/mipmap-${e.key}/ic_launcher.png', png);
        await _write('android/app/src/main/res/mipmap-${e.key}/ic_launcher_round.png', png);
      }

      // Web: round icons, maskable full-bleed, favicon.
      await _write('web/icons/Icon-192.png', await _render(logo, 192, shape: 'circle'));
      await _write('web/icons/Icon-512.png', await _render(logo, 512, shape: 'circle'));
      await _write('web/icons/Icon-maskable-192.png', await _render(logo, 192, shape: 'maskable'));
      await _write('web/icons/Icon-maskable-512.png', await _render(logo, 512, shape: 'maskable'));
      await _write('web/favicon.png', await _render(logo, 64, shape: 'circle'));

      // iOS: every size the asset catalog asks for, opaque squares.
      final contents = File('ios/Runner/Assets.xcassets/AppIcon.appiconset/Contents.json');
      if (await contents.exists()) {
        final json = jsonDecode(await contents.readAsString()) as Map<String, dynamic>;
        for (final img in (json['images'] as List).cast<Map<String, dynamic>>()) {
          final name = img['filename'] as String?;
          if (name == null) continue;
          final base = double.parse((img['size'] as String).split('x').first);
          final scale = int.parse((img['scale'] as String).replaceAll('x', ''));
          await _write('ios/Runner/Assets.xcassets/AppIcon.appiconset/$name', await _render(logo, (base * scale).round(), shape: 'square'));
        }
      }
    });
  });
}
