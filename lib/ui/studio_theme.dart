import 'package:flutter/material.dart';

/// Lumivex shares the signature palette of the TraceBolt extension.
const background = Color(0xff1e1d3a);
const panel = Color(0xff29274b);
const foreground = Color(0xfff0eefb);
const muted = Color(0xffb6b1d9);
const border = Color(0xff4c4873);
const gold = Color(0xffffd600);
const violet = Color(0xffbcb2ff);
const input = Color(0xff242241);
const selected = Color(0xff39345b);
const captionTrack = Color(0xff454023);
const error = Color(0xffff9fae);

ThemeData buildStudioTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: background,
    colorScheme: const ColorScheme.dark(
      primary: gold,
      onPrimary: background,
      secondary: violet,
      onSecondary: background,
      surface: panel,
      onSurface: foreground,
      error: error,
      onError: background,
      outline: border,
    ),
    textTheme: base.textTheme.apply(
      fontFamily: 'Roboto',
      bodyColor: foreground,
      displayColor: foreground,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: border)),
      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: gold)),
      filled: true,
      fillColor: input,
      isDense: true,
    ),
    dividerColor: border,
    iconTheme: const IconThemeData(color: foreground),
  );
}
