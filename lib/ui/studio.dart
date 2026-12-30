import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../domain/editor.dart';
import '../services/studio_api.dart';

const panel = Color(0xff171a26),
    background = Color(0xff0e1018),
    border = Color(0xff2a3042),
    mint = Color(0xff54e4ba),
    violet = Color(0xffab9bff),
    muted = Color(0xff9298ad);

class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});
  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  final editor = Editor();
  final api = StudioApi();
  final prompt = TextEditingController();
  String section = 'Media', language = 'Auto detect';
  bool busy = false, playing = false, video = false;
  String? status;
  Timer? timer;
  Uint8List? frame;
  String? frameKey;
  int frameRequest = 0;
  @override
  void initState() {
    super.initState();
    editor.addListener(_updated);
  }

  @override
  void dispose() {
    editor.removeListener(_updated);
    editor.dispose();
    prompt.dispose();
    timer?.cancel();
    super.dispose();
  }

  void _updated() {
    if (!mounted) return;
    setState(() {});
    final item = editor.atPlayhead;
    if (item == null || item.clip.asset.demo || playing) return;
    final key = '${item.clip.asset.id}:${item.sourceTime.toStringAsFixed(1)}';
    if (key == frameKey) return;
    frameKey = key;
    final request = ++frameRequest;
    api
        .frame(item.clip.asset.id, item.sourceTime)
        .then((bytes) {
          if (mounted && request == frameRequest) setState(() => frame = bytes);
        })
        .catchError((Object _) {
          if (mounted && request == frameRequest) setState(() => frame = null);
        });
  }

  Future<void> run(String message, Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = message;
    });
    try {
      await action();
      if (mounted) setState(() => status = 'Ready');
    } catch (e) {
      if (mounted) {
        setState(() => status = 'Action failed');
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void togglePlay() {
    if (playing) {
      timer?.cancel();
      setState(() => playing = false);
      _updated();
      return;
    }
    if (editor.position >= editor.duration) editor.seek(0);
    setState(() => playing = true);
    // Timeline-only playback: frame scrubbing is available for imported assets.
    timer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      if (editor.position >= editor.duration) {
        t.cancel();
        setState(() => playing = false);
        _updated();
      } else {
        editor.seek(editor.position + 0.1);
      }
    });
  }

  Future<void> importMedia() => run('Importing media…', () async {
    final files = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp4', 'mov', 'mkv', 'webm', 'jpg', 'jpeg', 'png'],
      allowMultiple: true,
      withData: true,
    );
    if (files == null) return;
    for (final file in files.files) {
      final bytes = file.bytes;
      if (bytes == null) {
        throw const FileSystemException('File data unavailable');
      }
      if (bytes.length > 100 * 1024 * 1024) {
        throw const FileSystemException('Maximum file size is 100 MB');
      }
      final asset = await api.upload(file.name, bytes);
      if (!mounted) return;
      editor.add(asset);
    }
  });
  Future<void> export() => run('Rendering video…', () async {
    if (editor.clips.isEmpty) {
      throw const FormatException('Add media before exporting');
    }
    if (editor.clips.any((c) => c.asset.demo)) {
      throw const FormatException(
        'Start a new project and import real media; the sample is a visual demo.',
      );
    }
    final data = await api.export(editor);
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Save MP4',
      fileName: 'cutline-export.mp4',
      type: FileType.custom,
      allowedExtensions: ['mp4'],
      bytes: data,
    );
    if (path != null && (Platform.isMacOS || Platform.isWindows)) {
      await File(path).writeAsBytes(data, flush: true);
    }
  });
  Future<void> autoCaption() => run('Transcribing timeline…', () async {
    if (editor.clips.any((c) => c.asset.demo)) {
      throw const FormatException(
        'Import real clips to generate a transcript. Sample captions are editable.',
      );
    }
    final result = await api.transcript(editor, language);
    if (mounted) editor.setCaptions(result);
  });
  Future<void> generate() =>
      run(video ? 'Generating video…' : 'Generating image…', () async {
        if (prompt.text.trim().isEmpty) {
          throw const FormatException('Describe what you want to create');
        }
        final asset = await api.generate(prompt.text.trim(), video);
        if (mounted) {
          editor.add(asset);
          setState(() => section = 'Media');
        }
      });
  void newProject() {
    editor.clear();
    setState(() => status = 'New project');
  }

  void setSection(String value) => setState(() => section = value);
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1000;
          return Column(
            children: [
              header(wide),
              if (wide)
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 245, child: sidebar()),
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(child: preview()),
                            SizedBox(height: 260, child: timeline()),
                          ],
                        ),
                      ),
                      SizedBox(width: 300, child: inspector()),
                    ],
                  ),
                )
              else
                Expanded(
                  child: Column(
                    children: [
                      Expanded(flex: 4, child: preview()),
                      SizedBox(height: 208, child: timeline()),
                      Expanded(flex: 3, child: sidebar(compact: true)),
                    ],
                  ),
                ),
              if (!wide) mobileNav(),
              if (wide) footer(),
            ],
          );
        },
      ),
    ),
  );
  Widget header(bool wide) => Container(
    height: wide ? 68 : 58,
    padding: EdgeInsets.symmetric(horizontal: wide ? 20 : 8),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: border)),
    ),
    child: Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: violet,
            borderRadius: BorderRadius.circular(11),
          ),
          child: const Icon(
            Icons.movie_creation_outlined,
            color: background,
            size: 23,
          ),
        ),
        const SizedBox(width: 6),
        const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'CUTLINE',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.5,
              ),
            ),
            Text(
              'S T U D I O',
              style: TextStyle(fontSize: 9, color: muted, letterSpacing: 1),
            ),
          ],
        ),
        if (wide) ...[
          const SizedBox(width: 38),
          Text(
            editor.clips.any((c) => c.asset.demo)
                ? 'Workspace / Alpine escape'
                : 'Workspace / Untitled project',
            style: const TextStyle(color: muted),
          ),
          const Spacer(),
          const Icon(Icons.cloud_off_outlined, size: 16, color: muted),
          const SizedBox(width: 7),
          const Text('Local session', style: TextStyle(color: muted)),
          const SizedBox(width: 22),
        ] else
          const Spacer(),
        IconButton(
          tooltip: 'New project',
          onPressed: busy ? null : newProject,
          icon: const Icon(Icons.note_add_outlined),
        ),
        FilledButton.icon(
          onPressed: busy ? null : export,
          icon: const Icon(Icons.ios_share_rounded, size: 17),
          label: const Text('Export'),
          style: FilledButton.styleFrom(
            backgroundColor: mint,
            foregroundColor: background,
            padding: EdgeInsets.symmetric(horizontal: wide ? 20 : 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
          ),
        ),
      ],
    ),
  );
  Widget footer() => Container(
    height: 30,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: border)),
    ),
    child: Row(
      children: [
        const Icon(Icons.circle, size: 8, color: mint),
        const SizedBox(width: 8),
        Text(
          status ?? 'Ready · visual sample',
          style: const TextStyle(color: muted, fontSize: 11),
        ),
        const Spacer(),
        Text(
          '${editor.ratio}  •  MP4 / 30 fps',
          style: const TextStyle(color: muted, fontSize: 11),
        ),
      ],
    ),
  );
  Widget mobileNav() => Container(
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: border)),
    ),
    height: 52,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        for (final entry in {
          'Media': Icons.video_library_outlined,
          'Edit': Icons.tune,
          'Captions': Icons.subtitles_outlined,
          'AI Studio': Icons.auto_awesome,
        }.entries)
          InkWell(
            onTap: () => setSection(entry.key),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  entry.value,
                  color: section == entry.key ? mint : muted,
                  size: 20,
                ),
                Text(
                  entry.key,
                  style: TextStyle(
                    fontSize: 10,
                    color: section == entry.key ? mint : muted,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
  Widget sidebar({bool compact = false}) => Container(
    decoration: const BoxDecoration(
      color: panel,
      border: Border(right: BorderSide(color: border)),
    ),
    child: Material(
      color: Colors.transparent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (final entry in {
                    'Media': Icons.video_library_outlined,
                    'Captions': Icons.subtitles_outlined,
                    'AI Studio': Icons.auto_awesome,
                  }.entries)
                    tab(entry.key, entry.value),
                ],
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: section == 'Media'
                  ? mediaPanel()
                  : section == 'Captions'
                  ? captionPanel()
                  : section == 'AI Studio'
                  ? aiPanel()
                  : editPanel(),
            ),
          ),
        ],
      ),
    ),
  );
  Widget tab(String label, IconData icon) => InkWell(
    onTap: () => setSection(label),
    borderRadius: BorderRadius.circular(8),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
      decoration: BoxDecoration(
        color: section == label ? const Color(0xff30304b) : background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: section == label ? violet : muted),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: section == label ? violet : muted,
            ),
          ),
        ],
      ),
    ),
  );
  Widget heading(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 4),
      Text(subtitle, style: const TextStyle(fontSize: 11, color: muted)),
      const SizedBox(height: 15),
    ],
  );
  Widget mediaPanel() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading('Media library', 'Import footage & stills'),
      OutlinedButton.icon(
        onPressed: busy ? null : importMedia,
        icon: const Icon(Icons.add, size: 17),
        label: const Text('Import media'),
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: violet),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      const SizedBox(height: 12),
      for (final asset in editor.assets)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: InkWell(
            onTap: () => editor.add(asset),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: border),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: asset.demo
                        ? Image.asset(
                            'assets/sample.jpg',
                            width: 64,
                            height: 44,
                            fit: BoxFit.cover,
                          )
                        : Container(
                            width: 64,
                            height: 44,
                            color: border,
                            child: Icon(
                              asset.image
                                  ? Icons.image_outlined
                                  : Icons.movie_outlined,
                              color: violet,
                            ),
                          ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          asset.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${asset.duration.toStringAsFixed(1)}s ${asset.demo ? '· Sample' : ''}',
                          style: const TextStyle(fontSize: 10, color: muted),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.add, size: 15, color: muted),
                ],
              ),
            ),
          ),
        ),
      const Divider(color: border),
      const Text(
        'AI WORKSPACE',
        style: TextStyle(fontSize: 10, color: muted, letterSpacing: 1.3),
      ),
      const SizedBox(height: 10),
      toolTile(
        Icons.auto_awesome,
        'Generate media',
        'Text to image & video',
        () => setSection('AI Studio'),
      ),
      toolTile(
        Icons.subtitles_outlined,
        'Auto captions',
        'Transcribe, edit, style',
        () => setSection('Captions'),
      ),
    ],
  );
  Widget toolTile(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) => ListTile(
    dense: true,
    contentPadding: EdgeInsets.zero,
    leading: Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: const Color(0xff2c2945),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(icon, color: violet, size: 17),
    ),
    title: Text(title, style: const TextStyle(fontSize: 12)),
    subtitle: Text(
      subtitle,
      style: const TextStyle(fontSize: 10, color: muted),
    ),
    trailing: const Icon(Icons.chevron_right, size: 16),
    onTap: onTap,
  );
  Widget preview() => Container(
    color: background,
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 7),
    child: Column(
      children: [
        Row(
          children: [
            const Icon(Icons.monitor_outlined, size: 17, color: muted),
            const SizedBox(width: 8),
            const Text(
              'Program monitor',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
            ),
            const Spacer(),
            DropdownButton<String>(
              value: editor.ratio,
              isDense: true,
              underline: const SizedBox(),
              items: ['16:9', '9:16', '1:1']
                  .map(
                    (r) => DropdownMenuItem(
                      value: r,
                      child: Text(r, style: const TextStyle(fontSize: 12)),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) editor.setRatio(v);
              },
            ),
          ],
        ),
        const SizedBox(height: 9),
        Expanded(
          child: Center(
            child: AspectRatio(
              aspectRatio: editor.ratio == '9:16'
                  ? 9 / 16
                  : editor.ratio == '1:1'
                  ? 1
                  : 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (editor.atPlayhead?.clip.asset.demo == true)
                      Image.asset('assets/sample.jpg', fit: BoxFit.cover)
                    else if (frame != null && editor.atPlayhead != null)
                      Image.memory(frame!, fit: BoxFit.contain)
                    else
                      const ColoredBox(
                        color: Colors.black,
                        child: Center(
                          child: Icon(
                            Icons.video_file_outlined,
                            size: 40,
                            color: muted,
                          ),
                        ),
                      ),
                    if (editor.activeCaption case final caption?)
                      Positioned(
                        bottom: 16,
                        left: 12,
                        right: 12,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: editor.style == CaptionStyle.minimal
                                  ? Colors.transparent
                                  : Colors.black87,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              caption.text,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: editor.style == CaptionStyle.bold
                                    ? Colors.yellowAccent
                                    : Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: editor.style == CaptionStyle.bold
                                    ? 18
                                    : 14,
                                shadows: const [
                                  Shadow(color: Colors.black, blurRadius: 5),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      top: 10,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          editor.atPlayhead?.clip.asset.demo == true
                              ? 'SAMPLE'
                              : 'FRAME PREVIEW',
                          style: const TextStyle(
                            fontSize: 9,
                            color: Colors.white,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Row(
          children: [
            Text(
              editor.timecode,
              style: const TextStyle(
                color: mint,
                fontFeatures: [FontFeature.tabularFigures()],
                fontSize: 12,
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Beginning',
              onPressed: () => editor.seek(0),
              icon: const Icon(Icons.skip_previous, size: 20),
            ),
            IconButton(
              tooltip: playing ? 'Pause timeline' : 'Play timeline',
              onPressed: togglePlay,
              icon: Icon(
                playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
                size: 34,
                color: mint,
              ),
            ),
            IconButton(
              tooltip: 'End',
              onPressed: () => editor.seek(editor.duration),
              icon: const Icon(Icons.skip_next, size: 20),
            ),
            const Spacer(),
            Text(
              Editor.formatTime(editor.duration),
              style: const TextStyle(color: muted, fontSize: 12),
            ),
          ],
        ),
      ],
    ),
  );
  Widget timeline() => Container(
    decoration: const BoxDecoration(
      color: panel,
      border: Border(top: BorderSide(color: border)),
    ),
    padding: const EdgeInsets.fromLTRB(12, 9, 12, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'Timeline',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            toolIcon(Icons.undo, 'Undo', editor.canUndo ? editor.undo : null),
            toolIcon(Icons.redo, 'Redo', editor.canRedo ? editor.redo : null),
            toolIcon(
              Icons.content_cut,
              'Split at playhead',
              editor.current != null ? editor.split : null,
            ),
            toolIcon(
              Icons.delete_outline,
              'Delete clip',
              editor.current != null ? editor.remove : null,
            ),
          ],
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (ctx, c) {
              final w = c.maxWidth - 45;
              final total = editor.duration > 0 ? editor.duration : 1.0;
              return Column(
                children: [
                  Row(
                    children: [
                      const SizedBox(width: 45),
                      for (int i = 0; i < 5; i++)
                        Expanded(
                          child: Text(
                            Editor.formatTime(total * i / 5).substring(0, 5),
                            style: const TextStyle(color: muted, fontSize: 10),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 45,
                          child: Text(
                            'V1',
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (d) =>
                                editor.seek((d.localPosition.dx / w) * total),
                            onHorizontalDragUpdate: (d) =>
                                editor.seek((d.localPosition.dx / w) * total),
                            child: Stack(
                              children: [
                                Row(
                                  children: [
                                    for (
                                      int i = 0;
                                      i < editor.clips.length;
                                      i++
                                    )
                                      Expanded(
                                        flex: (editor.clips[i].duration * 100)
                                            .round()
                                            .clamp(1, 100000),
                                        child: GestureDetector(
                                          onTap: () => editor.select(i),
                                          child: Container(
                                            margin: const EdgeInsets.only(
                                              right: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xff34325b),
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                              border: Border.all(
                                                color: editor.selected == i
                                                    ? violet
                                                    : const Color(0xff615492),
                                                width: editor.selected == i
                                                    ? 2
                                                    : 1,
                                              ),
                                            ),
                                            child: ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  if (editor
                                                      .clips[i]
                                                      .asset
                                                      .demo)
                                                    Opacity(
                                                      opacity: .65,
                                                      child: Image.asset(
                                                        'assets/sample.jpg',
                                                        fit: BoxFit.cover,
                                                      ),
                                                    ),
                                                  Align(
                                                    alignment:
                                                        Alignment.bottomLeft,
                                                    child: Container(
                                                      color: Colors.black54,
                                                      padding:
                                                          const EdgeInsets.all(
                                                            4,
                                                          ),
                                                      child: Text(
                                                        editor
                                                            .clips[i]
                                                            .asset
                                                            .name,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 10,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                Positioned(
                                  left: (w * editor.position / total).clamp(
                                    0,
                                    w - 2,
                                  ),
                                  top: 0,
                                  bottom: 0,
                                  child: const IgnorePointer(
                                    child: ColoredBox(
                                      color: mint,
                                      child: SizedBox(width: 2),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 27,
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 45,
                          child: Text(
                            'CC',
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                        ),
                        Expanded(
                          child: Stack(
                            children: [
                              for (final cap in editor.captions)
                                Positioned(
                                  left: w * cap.start / total,
                                  width: (w * (cap.end - cap.start) / total - 2)
                                      .clamp(1, w),
                                  top: 0,
                                  bottom: 0,
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: const Color(0xff214d49),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      cap.text,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: mint,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      const SizedBox(
                        width: 45,
                        child: Text(
                          'Seek',
                          style: TextStyle(color: muted, fontSize: 10),
                        ),
                      ),
                      Expanded(
                        child: SizedBox(
                          height: 22,
                          child: Slider(
                            value: editor.position.clamp(0, total),
                            max: total,
                            onChanged: editor.seek,
                            activeColor: mint,
                            inactiveColor: border,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
  Widget toolIcon(IconData icon, String tip, VoidCallback? onPressed) =>
      SizedBox(
        width: 34,
        height: 32,
        child: IconButton(
          tooltip: tip,
          padding: EdgeInsets.zero,
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
        ),
      );
  Widget inspector() => Container(
    decoration: const BoxDecoration(
      color: panel,
      border: Border(left: BorderSide(color: border)),
    ),
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(15),
      child: editPanel(),
    ),
  );
  Widget editPanel() {
    final clip = editor.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading('Inspector', 'Clip controls'),
        if (clip == null)
          const Text('Select a clip to edit.', style: TextStyle(color: muted))
        else ...[
          Text(
            clip.asset.name,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          const Text(
            'TRIM RANGE',
            style: TextStyle(fontSize: 10, color: muted, letterSpacing: 1),
          ),
          RangeSlider(
            values: RangeValues(clip.start, clip.end),
            max: clip.asset.duration,
            activeColor: violet,
            labels: RangeLabels(
              clip.start.toStringAsFixed(1),
              clip.end.toStringAsFixed(1),
            ),
            onChanged: (r) => editor.trim(r.start, r.end),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${clip.start.toStringAsFixed(1)}s',
                style: const TextStyle(color: muted),
              ),
              Text(
                '${clip.end.toStringAsFixed(1)}s',
                style: const TextStyle(color: muted),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'AUDIO VOLUME',
            style: TextStyle(fontSize: 10, color: muted, letterSpacing: 1),
          ),
          Row(
            children: [
              const Icon(Icons.volume_up_outlined, color: muted, size: 18),
              Expanded(
                child: Slider(
                  value: clip.volume,
                  max: 2,
                  onChanged: editor.setVolume,
                ),
              ),
              Text(
                '${(clip.volume * 100).round()}%',
                style: const TextStyle(fontSize: 11),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => editor.move(-1),
                  icon: const Icon(Icons.arrow_back, size: 15),
                  label: const Text('Earlier'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => editor.move(1),
                  icon: const Icon(Icons.arrow_forward, size: 15),
                  label: const Text('Later'),
                ),
              ),
            ],
          ),
        ],
        const Divider(color: border, height: 28),
        const Text(
          'CAPTION STYLE',
          style: TextStyle(fontSize: 10, color: muted, letterSpacing: 1),
        ),
        const SizedBox(height: 8),
        for (final style in CaptionStyle.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              onTap: () => editor.setStyle(style),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: editor.style == style ? mint : border,
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      style.name.toUpperCase(),
                      style: TextStyle(
                        color: style == CaptionStyle.bold
                            ? Colors.yellowAccent
                            : Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    const Spacer(),
                    if (editor.style == style)
                      const Icon(Icons.check_circle, color: mint, size: 16),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget captionPanel() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading('AI captions', 'Multilingual speech to text'),
      DropdownButtonFormField<String>(
        initialValue: language,
        isExpanded: true,
        items:
            [
                  'Auto detect',
                  'English',
                  'Hindi',
                  'Gujarati',
                  'Hinglish',
                  'Gunglish',
                  'Urdu',
                  'Spanish',
                  'Arabic',
                ]
                .map(
                  (v) => DropdownMenuItem(
                    value: v,
                    child: Text(v, style: const TextStyle(fontSize: 12)),
                  ),
                )
                .toList(),
        onChanged: (v) {
          if (v != null) setState(() => language = v);
        },
      ),
      const SizedBox(height: 10),
      FilledButton.icon(
        onPressed: busy ? null : autoCaption,
        icon: const Icon(Icons.auto_awesome, size: 16),
        label: const Text('Auto caption'),
      ),
      const SizedBox(height: 6),
      OutlinedButton.icon(
        onPressed: editor.duration > 0 ? () => editCaption(null) : null,
        icon: const Icon(Icons.add, size: 16),
        label: const Text('Add caption'),
      ),
      const SizedBox(height: 12),
      for (int i = 0; i < editor.captions.length; i++)
        ListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(
            editor.captions[i].text,
            style: const TextStyle(fontSize: 12),
          ),
          subtitle: Text(
            '${Editor.formatTime(editor.captions[i].start)} – ${Editor.formatTime(editor.captions[i].end)}',
            style: const TextStyle(color: muted, fontSize: 10),
          ),
          trailing: IconButton(
            tooltip: 'Edit caption',
            onPressed: () => editCaption(i),
            icon: const Icon(Icons.edit_outlined, size: 16),
          ),
          onTap: () => editor.seek(editor.captions[i].start),
        ),
    ],
  );
  Future<void> editCaption(int? index) async {
    final old = index == null ? null : editor.captions[index];
    final a = TextEditingController(
          text: (old?.start ?? editor.position).toStringAsFixed(2),
        ),
        b = TextEditingController(
          text: (old?.end ?? (editor.position + 2).clamp(0, editor.duration))
              .toStringAsFixed(2),
        ),
        t = TextEditingController(text: old?.text ?? '');
    final result = await showDialog<Caption>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit caption'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: a,
                decoration: const InputDecoration(labelText: 'Start seconds'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: b,
                decoration: const InputDecoration(labelText: 'End seconds'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: t,
                decoration: const InputDecoration(labelText: 'Caption text'),
                maxLines: 3,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final start = double.tryParse(a.text),
                  end = double.tryParse(b.text);
              if (start != null &&
                  end != null &&
                  start >= 0 &&
                  end > start &&
                  end <= editor.duration &&
                  t.text.trim().isNotEmpty) {
                Navigator.pop(ctx, Caption(start, end, t.text.trim()));
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    a.dispose();
    b.dispose();
    t.dispose();
    if (result != null && mounted) {
      final list = editor.captions.toList();
      if (index == null) {
        list.add(result);
      } else {
        list[index] = result;
      }
      editor.setCaptions(list);
    }
  }

  Widget aiPanel() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading('AI Studio', 'Create original media from a prompt'),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(
            value: false,
            label: Text('Image'),
            icon: Icon(Icons.image_outlined, size: 15),
          ),
          ButtonSegment(
            value: true,
            label: Text('Video'),
            icon: Icon(Icons.videocam_outlined, size: 15),
          ),
        ],
        selected: {video},
        onSelectionChanged: (v) => setState(() => video = v.first),
      ),
      const SizedBox(height: 14),
      TextField(
        controller: prompt,
        maxLines: 4,
        decoration: InputDecoration(
          hintText: video
              ? 'A slow cinematic dolly through a misty forest…'
              : 'A warm cinematic sunset over a mountain lake…',
        ),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: busy ? null : generate,
        icon: const Icon(Icons.auto_awesome, size: 17),
        label: Text(video ? 'Generate video' : 'Generate image'),
      ),
      const SizedBox(height: 10),
      const Text(
        'Requires a configured AI provider. Generation may incur charges. Generated assets are added to the timeline.',
        style: TextStyle(color: muted, fontSize: 11),
      ),
      if (busy) ...[
        const SizedBox(height: 12),
        const LinearProgressIndicator(),
      ],
    ],
  );
}
