import 'dart:math' as math;

import 'package:flutter/foundation.dart';

@immutable
class MediaAsset {
  const MediaAsset({
    required this.id,
    required this.name,
    required this.duration,
    this.image = false,
    this.demo = false,
  });
  final String id, name;
  final double duration;
  final bool image, demo;
  factory MediaAsset.fromJson(Map<String, dynamic> json) => MediaAsset(
    id: json['id'] as String,
    name: json['name'] as String,
    duration: (json['duration'] as num).toDouble(),
    image: json['image'] as bool? ?? false,
  );
}

@immutable
class Clip {
  const Clip({
    required this.id,
    required this.asset,
    required this.start,
    required this.end,
    this.volume = 1,
  });
  final String id;
  final MediaAsset asset;
  final double start, end, volume;
  double get duration => end - start;
  Clip copyWith({String? id, double? start, double? end, double? volume}) =>
      Clip(
        id: id ?? this.id,
        asset: asset,
        start: start ?? this.start,
        end: end ?? this.end,
        volume: volume ?? this.volume,
      );
  Map<String, dynamic> toJson() => {
    'asset_id': asset.id,
    'start': start,
    'end': end,
    'volume': volume,
  };
}

@immutable
class Caption {
  const Caption(this.start, this.end, this.text);
  final double start, end;
  final String text;
  factory Caption.fromJson(Map<String, dynamic> json) => Caption(
    (json['start'] as num).toDouble(),
    (json['end'] as num).toDouble(),
    json['text'] as String,
  );
  Map<String, dynamic> toJson() => {'start': start, 'end': end, 'text': text};
}

enum CaptionStyle { studio, bold, minimal }

class Editor extends ChangeNotifier {
  Editor({bool demo = true}) {
    if (demo) {
      const sample = MediaAsset(
        id: 'demo',
        name: 'Alpine escape',
        duration: 12,
        demo: true,
        image: true,
      );
      _assets.add(sample);
      _clips.addAll([
        const Clip(id: '0', asset: sample, start: 0, end: 5),
        const Clip(id: '1', asset: sample, start: 5, end: 9),
        const Clip(id: '2', asset: sample, start: 9, end: 12),
      ]);
      selected = 0;
      _serial = 3;
      _captions.addAll([
        const Caption(0, 4, 'Somewhere beyond the noise.'),
        const Caption(4, 8, 'Take the slower road.'),
        const Caption(8, 12, 'Find your own horizon.'),
      ]);
    }
  }
  final _assets = <MediaAsset>[];
  final _clips = <Clip>[];
  final _captions = <Caption>[];
  final _undo = <({List<Clip> clips, List<Caption> captions})>[];
  final _redo = <({List<Clip> clips, List<Caption> captions})>[];
  int _serial = 0;
  int selected = -1;
  double position = 0;
  CaptionStyle style = CaptionStyle.studio;
  String ratio = '16:9';
  List<MediaAsset> get assets => List.unmodifiable(_assets);
  List<Clip> get clips => List.unmodifiable(_clips);
  List<Caption> get captions => List.unmodifiable(_captions);
  double get duration => _clips.fold(0.0, (sum, clip) => sum + clip.duration);
  Clip? get current =>
      selected >= 0 && selected < _clips.length ? _clips[selected] : null;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  double offset(int index) =>
      _clips.take(index).fold(0.0, (sum, clip) => sum + clip.duration);
  ({Clip clip, double sourceTime})? get atPlayhead {
    var t = position;
    for (final clip in _clips) {
      if (t < clip.duration || clip == _clips.last) {
        return (clip: clip, sourceTime: clip.start + t.clamp(0, clip.duration));
      }
      t -= clip.duration;
    }
    return null;
  }

  void _save() {
    _undo.add((clips: List.of(_clips), captions: List.of(_captions)));
    _redo.clear();
  }

  void _changed() {
    selected = _clips.isEmpty ? -1 : selected.clamp(0, _clips.length - 1);
    position = position.clamp(0, duration);
    notifyListeners();
  }

  void select(int index) {
    selected = index;
    position = offset(index);
    _changed();
  }

  void seek(double value) {
    position = value.clamp(0, duration);
    notifyListeners();
  }

  void clear() {
    _save();
    _clips.clear();
    _captions.clear();
    _changed();
  }

  void add(MediaAsset asset) {
    _save();
    if (!_assets.any((a) => a.id == asset.id)) _assets.add(asset);
    _clips.add(
      Clip(id: '${_serial++}', asset: asset, start: 0, end: asset.duration),
    );
    selected = _clips.length - 1;
    position = offset(selected);
    _changed();
  }

  void trim(double start, double end) {
    final clip = current;
    if (clip == null ||
        !start.isFinite ||
        !end.isFinite ||
        start < 0 ||
        end > clip.asset.duration ||
        end - start < 0.1) {
      return;
    }
    _save();
    _clips[selected] = clip.copyWith(start: start, end: end);
    _captions.clear();
    _changed();
  }

  void split() {
    final clip = current;
    if (clip == null) return;
    final at = clip.start + position - offset(selected);
    if (at - clip.start < 0.1 || clip.end - at < 0.1) return;
    _save();
    _clips[selected] = clip.copyWith(end: at);
    _clips.insert(selected + 1, clip.copyWith(id: '${_serial++}', start: at));
    selected++;
    _changed();
  }

  void remove() {
    if (current == null) return;
    _save();
    _clips.removeAt(selected);
    _captions.clear();
    _changed();
  }

  void move(int delta) {
    final to = selected + delta;
    if (current == null || to < 0 || to >= _clips.length) return;
    _save();
    final c = _clips.removeAt(selected);
    _clips.insert(to, c);
    selected = to;
    _captions.clear();
    position = offset(to);
    _changed();
  }

  void setVolume(double value) {
    if (current == null) return;
    _save();
    _clips[selected] = current!.copyWith(volume: value.clamp(0, 2));
    _changed();
  }

  void setCaptions(List<Caption> value) {
    _save();
    _captions
      ..clear()
      ..addAll(
        value.where(
          (c) => c.start >= 0 && c.end > c.start && c.end <= duration + 0.05,
        ),
      );
    _changed();
  }

  void setStyle(CaptionStyle value) {
    style = value;
    notifyListeners();
  }

  void setRatio(String value) {
    ratio = value;
    notifyListeners();
  }

  void undo() {
    if (!canUndo) return;
    _redo.add((clips: List.of(_clips), captions: List.of(_captions)));
    final s = _undo.removeLast();
    _clips
      ..clear()
      ..addAll(s.clips);
    _captions
      ..clear()
      ..addAll(s.captions);
    _changed();
  }

  void redo() {
    if (!canRedo) return;
    _undo.add((clips: List.of(_clips), captions: List.of(_captions)));
    final s = _redo.removeLast();
    _clips
      ..clear()
      ..addAll(s.clips);
    _captions
      ..clear()
      ..addAll(s.captions);
    _changed();
  }

  Caption? get activeCaption {
    for (final c in _captions) {
      if (c.start <= position && c.end > position) return c;
    }
    return null;
  }

  Map<String, dynamic> renderSpec() => {
    'clips': _clips.map((c) => c.toJson()).toList(),
    'captions': _captions.map((c) => c.toJson()).toList(),
    'style': style.name,
    'ratio': ratio,
  };
  String get timecode => formatTime(position);
  static String formatTime(double seconds) {
    final ms = (math.max(0, seconds) * 1000).round();
    return '${(ms ~/ 60000).toString().padLeft(2, '0')}:${(ms ~/ 1000 % 60).toString().padLeft(2, '0')}.${(ms % 1000 ~/ 10).toString().padLeft(2, '0')}';
  }
}
