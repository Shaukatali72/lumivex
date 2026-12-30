import 'dart:io';
import 'dart:ui' as ui;

import 'package:lumivex/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> loadFont(String name, List<String> files) async {
  final loader = FontLoader(name);
  for (final file in files) {
    loader.addFont(
      File(
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/$file',
      ).readAsBytes().then(ByteData.sublistView),
    );
  }
  await loader.load();
}

void main() {
  for (final viewport in [
    ('desktop', const Size(1440, 900)),
    ('mobile', const Size(390, 844)),
  ]) {
    testWidgets('capture ${viewport.$1} layout', (tester) async {
      await tester.runAsync(() async {
        await loadFont('Roboto', [
          'Roboto-Regular.ttf',
          'Roboto-Medium.ttf',
          'Roboto-Bold.ttf',
        ]);
        await loadFont('MaterialIcons', ['MaterialIcons-Regular.otf']);
        await Directory('docs/screenshots').create(recursive: true);
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport.$2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(key: key, child: const LumivexApp()),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await precacheImage(
          const AssetImage("assets/sample.jpg"),
          tester.element(find.byType(Scaffold)),
        );
        await precacheImage(
          const AssetImage("assets/lumivex-icon.png"),
          tester.element(find.byType(Scaffold)),
        );
      });
      await tester.pumpAndSettle();
      Future<void> capture(String name) async {
        expect(tester.takeException(), isNull);
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1.5);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('docs/screenshots/${viewport.$1}-$name.png')
              .writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await capture('editor');
      await tester.tap(find.text('Captions').first);
      await tester.pumpAndSettle();
      await capture('captions');
      await tester.tap(find.text('AI Studio').first);
      await tester.pumpAndSettle();
      await capture('ai');
    }, skip: Platform.environment['CAPTURE_SCREENSHOTS'] != '1');
  }
}
