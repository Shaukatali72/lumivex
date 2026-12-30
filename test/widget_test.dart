import 'package:cutline_studio/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final size in [const Size(1440, 900), const Size(390, 844)]) {
    testWidgets('editor layout at ${size.width}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const CutlineApp());
      await tester.pumpAndSettle();
      expect(find.text('Timeline'), findsOneWidget);
      expect(find.text('Export'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Captions').first);
      await tester.pumpAndSettle();
      expect(find.text('AI captions'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('AI Studio').first);
      await tester.pumpAndSettle();
      expect(find.text('Generate image'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
