import 'package:flutter/material.dart';

import 'ui/studio.dart';

void main() => runApp(const CutlineApp());

class CutlineApp extends StatelessWidget {
  const CutlineApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Cutline Studio',
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: const Color(0xff0e1018),
      colorScheme: const ColorScheme.dark(
        primary: Color(0xffab9bff),
        secondary: Color(0xff54e4ba),
        surface: Color(0xff171a26),
      ),
      textTheme: ThemeData.dark().textTheme.apply(
        fontFamily: 'Roboto',
        bodyColor: const Color(0xffe9ebf5),
        displayColor: const Color(0xffe9ebf5),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        filled: true,
        fillColor: Color(0xff10131e),
        isDense: true,
      ),
    ),
    home: const StudioScreen(),
  );
}
