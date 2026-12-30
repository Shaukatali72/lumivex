import 'package:flutter/material.dart';

import 'ui/studio.dart';
import 'ui/studio_theme.dart';

void main() => runApp(const LumivexApp());

class LumivexApp extends StatelessWidget {
  const LumivexApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Lumivex',
    debugShowCheckedModeBanner: false,
    theme: buildStudioTheme(),
    home: const StudioScreen(),
  );
}
