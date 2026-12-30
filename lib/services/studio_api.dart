import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../domain/editor.dart';

class StudioApi {
  StudioApi({String? baseUrl, String? token})
    : baseUrl =
          (baseUrl ??
                  const String.fromEnvironment(
                    'LUMIVEX_API_URL',
                    defaultValue: 'http://127.0.0.1:8765',
                  ))
              .replaceFirst(RegExp(r'/$'), ''),
      token = token ?? const String.fromEnvironment('LUMIVEX_API_TOKEN');
  final String baseUrl, token;
  Map<String, String> get headers => {
    'Content-Type': 'application/json',
    if (token.isNotEmpty) 'Authorization': 'Bearer $token',
  };
  Uri uri(String path) => Uri.parse('$baseUrl$path');
  Future<Map<String, dynamic>> _json(http.Response response) async {
    final Object? body;
    try {
      body = jsonDecode(response.body);
    } catch (_) {
      throw HttpException('Service returned HTTP ${response.statusCode}');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        body is Map
            ? '${body['detail'] ?? 'Request failed'}'
            : 'Request failed',
      );
    }
    if (body is! Map<String, dynamic>) {
      throw const FormatException('Invalid service response');
    }
    return body;
  }

  Future<MediaAsset> upload(String name, Uint8List bytes) async {
    final res = await http
        .post(
          uri('/assets'),
          headers: {
            ...headers,
            'Content-Type': 'application/octet-stream',
            'X-Filename': Uri.encodeComponent(name),
          },
          body: bytes,
        )
        .timeout(const Duration(minutes: 3));
    return MediaAsset.fromJson(await _json(res));
  }

  Future<Map<String, dynamic>> _post(
    String route,
    Map<String, dynamic> data,
  ) async => _json(
    await http
        .post(uri(route), headers: headers, body: jsonEncode(data))
        .timeout(const Duration(minutes: 10)),
  );
  Future<List<Caption>> transcript(Editor editor, String language) async {
    final result = await _post('/transcript', {
      'clips': editor.renderSpec()['clips'],
      'language': language,
    });
    return (result['captions'] as List)
        .map((c) => Caption.fromJson(c as Map<String, dynamic>))
        .toList();
  }

  Future<MediaAsset> generate(String prompt, bool video) async =>
      MediaAsset.fromJson(
        await _post('/generate', {
          'prompt': prompt,
          'kind': video ? 'video' : 'image',
        }),
      );
  Future<Uint8List> frame(String asset, double time) async {
    final res = await http
        .get(
          uri('/assets/$asset/frame?t=${time.toStringAsFixed(2)}'),
          headers: headers,
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw const HttpException('Frame unavailable');
    return res.bodyBytes;
  }

  Future<Uint8List> export(Editor editor) async {
    final result = await _post('/render', editor.renderSpec());
    final res = await http
        .get(uri('/renders/${result['id']}'), headers: headers)
        .timeout(const Duration(minutes: 5));
    if (res.statusCode != 200) throw const HttpException('Download failed');
    return res.bodyBytes;
  }
}
