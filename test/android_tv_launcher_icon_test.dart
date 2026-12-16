import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

String _androidAttribute(String source, String element, String attribute) {
  final elementTag = RegExp('<$element\\b[^>]*>').firstMatch(source)!.group(0)!;
  return RegExp(
    'android:$attribute="([^"]+)"',
  ).firstMatch(elementTag)!.group(1)!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('TV launcher icons meet density-specific sizes', () async {
    const expectedSizes = {
      'mdpi': 48,
      'hdpi': 72,
      'xhdpi': 96,
      'xxhdpi': 144,
      'xxxhdpi': 192,
    };

    for (final MapEntry(key: density, value: size) in expectedSizes.entries) {
      final file = File(
        'android/app/src/main/res/'
        'mipmap-television-$density/ic_launcher.webp',
      );
      expect(file.existsSync(), isTrue, reason: 'missing ${file.path}');

      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      final frame = await codec.getNextFrame();
      expect(
        (frame.image.width, frame.image.height),
        (size, size),
        reason: file.path,
      );
      frame.image.dispose();
      codec.dispose();
    }
  });

  test('TV adaptive launcher icon stays centered in the safe zone', () async {
    final adaptiveIcon = File(
      'android/app/src/main/res/'
      'mipmap-television-anydpi-v26/ic_launcher.xml',
    ).readAsStringSync();
    expect(
      _androidAttribute(adaptiveIcon, 'foreground', 'drawable'),
      '@drawable/ic_launcher_foreground_tv',
    );
    expect(
      _androidAttribute(adaptiveIcon, 'background', 'drawable'),
      '@color/ic_launcher_background',
    );

    final (bounds, _) = await _foregroundGlyph('ic_launcher_foreground_tv');
    const safeZone = ui.Rect.fromLTWH(18, 18, 72, 72);

    expect(bounds.left, greaterThanOrEqualTo(safeZone.left - 0.01));
    expect(bounds.top, greaterThanOrEqualTo(safeZone.top - 0.01));
    expect(bounds.right, lessThanOrEqualTo(safeZone.right + 0.01));
    expect(bounds.bottom, lessThanOrEqualTo(safeZone.bottom + 0.01));
    expect(bounds.center.dx, closeTo(safeZone.center.dx, 0.5));
    expect(bounds.center.dy, closeTo(safeZone.center.dy, 0.5));
    expect(bounds.height, closeTo(72, 0.5));
  });

  test('phone adaptive launcher glyph stays centered at its size', () async {
    for (final name in ['ic_launcher', 'ic_launcher_round']) {
      final adaptiveIcon = File(
        'android/app/src/main/res/mipmap-anydpi-v26/$name.xml',
      ).readAsStringSync();
      expect(
        _androidAttribute(adaptiveIcon, 'foreground', 'drawable'),
        '@drawable/ic_launcher_foreground',
        reason: name,
      );
      expect(
        _androidAttribute(adaptiveIcon, 'background', 'drawable'),
        '@color/ic_launcher_background',
        reason: name,
      );
      expect(
        _androidAttribute(adaptiveIcon, 'monochrome', 'drawable'),
        '@drawable/ic_launcher_monochrome',
        reason: name,
      );
    }

    final (bounds, radius) = await _foregroundGlyph('ic_launcher_foreground');
    expect(bounds.center.dx, closeTo(54, 0.5));
    expect(bounds.center.dy, closeTo(54, 0.5));
    expect(bounds.width, closeTo(43.75, 0.5));
    expect(bounds.height, closeTo(54.25, 0.5));
    expect(radius, lessThanOrEqualTo(33));

    final (monoBounds, _) = await _foregroundGlyph('ic_launcher_monochrome');
    expect(monoBounds.center.dx, closeTo(bounds.center.dx, 0.1));
    expect(monoBounds.center.dy, closeTo(bounds.center.dy, 0.1));
  });
}

Future<(ui.Rect, double)> _foregroundGlyph(String drawable) async {
  final imageFile = File('android/app/src/main/res/drawable/$drawable.png');
  expect(imageFile.existsSync(), isTrue, reason: 'missing ${imageFile.path}');
  final codec = await ui.instantiateImageCodec(await imageFile.readAsBytes());
  addTearDown(codec.dispose);
  final image = (await codec.getNextFrame()).image;
  addTearDown(image.dispose);
  expect((image.width, image.height), (432, 432));
  final pixels = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  const size = 108.0;
  var maxRadiusSquared = 0.0;
  var left = image.width;
  var top = image.height;
  var right = 0;
  var bottom = 0;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final alpha = pixels.getUint8((y * image.width + x) * 4 + 3);
      if (alpha == 0) continue;
      final dx = ((x + 0.5 - image.width / 2).abs() + 0.5) * size / image.width;
      final dy =
          ((y + 0.5 - image.height / 2).abs() + 0.5) * size / image.height;
      maxRadiusSquared = math.max(maxRadiusSquared, dx * dx + dy * dy);
      if (alpha < 128) continue;
      if (x < left) left = x;
      if (y < top) top = y;
      if (x + 1 > right) right = x + 1;
      if (y + 1 > bottom) bottom = y + 1;
    }
  }
  expect(right, greaterThan(left));
  expect(bottom, greaterThan(top));
  final bounds = ui.Rect.fromLTRB(
    size * left / image.width,
    size * top / image.height,
    size * right / image.width,
    size * bottom / image.height,
  );
  return (bounds, math.sqrt(maxRadiusSquared));
}
