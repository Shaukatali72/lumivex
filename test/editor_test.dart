import 'package:cutline_studio/domain/editor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('split preserves duration, undo and redo restore timeline', () {
    final editor = Editor();
    editor.seek(2);
    editor.split();
    expect(editor.clips.length, 4);
    expect(editor.duration, 12);
    editor.undo();
    expect(editor.clips.length, 3);
    editor.redo();
    expect(editor.clips.length, 4);
    editor.dispose();
  });
  test('trim, reorder, volume and serialize validated editing state', () {
    final editor = Editor(demo: false);
    const a = MediaAsset(id: 'a', name: 'A', duration: 10);
    const b = MediaAsset(id: 'b', name: 'B', duration: 5);
    editor.add(a);
    editor.add(b);
    editor.move(-1);
    expect(editor.clips.first.asset, b);
    editor.trim(1, 4);
    expect(editor.duration, 13);
    editor.trim(4, 2);
    expect(editor.duration, 13);
    editor.setVolume(.5);
    expect((editor.renderSpec()['clips'] as List).first['volume'], .5);
    editor.setCaptions([
      const Caption(0, 2, 'Kem cho, hello!'),
      const Caption(13, 14, 'Invalid'),
    ]);
    expect(editor.captions.length, 1);
    editor.dispose();
  });
}
