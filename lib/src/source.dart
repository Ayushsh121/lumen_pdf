import 'dart:convert';
import 'dart:typed_data';

import 'platform_stub.dart' if (dart.library.io) 'platform_io.dart';

/// Thrown when a PDF cannot be resolved or loaded.
class LumenPdfException implements Exception {
  /// Creates an exception with a readable [message].
  const LumenPdfException(this.message, {this.statusCode});

  /// What went wrong.
  final String message;

  /// HTTP status, when the server answered with an error.
  final int? statusCode;

  @override
  String toString() => message;
}

/// Where a PDF comes from, after [LumenPdfSource.from] has worked it out.
sealed class LumenPdfSource {
  const LumenPdfSource();

  /// Works out what [input] is.
  ///
  /// Accepts a `http(s)` URL, [Uri], local file path, `File`, `asset:` or
  /// `assets/` path, base64 or `data:` string, bytes, or a JSON map/string
  /// that holds any of those under a common key such as `url` or `base64`.
  factory LumenPdfSource.from(Object? input) => _resolve(input, 0);
}

/// A PDF behind a `http` or `https` URL.
final class LumenPdfUrl extends LumenPdfSource {
  /// Creates a URL source.
  const LumenPdfUrl(this.url);

  /// The address to download.
  final Uri url;
}

/// A PDF in the app's asset bundle.
final class LumenPdfAsset extends LumenPdfSource {
  /// Creates an asset source.
  const LumenPdfAsset(this.name);

  /// Asset name as declared in `pubspec.yaml`.
  final String name;
}

/// A PDF on the device's file system.
final class LumenPdfFile extends LumenPdfSource {
  /// Creates a file source.
  const LumenPdfFile(this.path);

  /// Absolute path of the file.
  final String path;
}

/// A PDF already in memory.
final class LumenPdfBytes extends LumenPdfSource {
  /// Creates an in-memory source.
  const LumenPdfBytes(this.bytes);

  /// The document's bytes.
  final Uint8List bytes;
}

const _jsonKeys = [
  'base64', 'pdfbase64', 'filebase64', //
  'url', 'pdfurl', 'fileurl', 'documenturl', 'downloadurl', 'link', 'uri',
  'path', 'filepath', 'pdf', 'file', 'document', 'content', 'bytes',
  'data', 'result', 'response',
];

LumenPdfSource _resolve(Object? input, int depth) {
  if (depth > 6) {
    throw const LumenPdfException('The data is nested too deeply.');
  }
  if (input is LumenPdfSource) return input;
  if (input is Uint8List) return LumenPdfBytes(input);
  if (input is Uri) {
    if (input.isScheme('file')) return LumenPdfFile(input.toFilePath());
    return _resolve(input.toString(), depth + 1);
  }
  if (input is String) return _resolveString(input.trim(), depth);
  if (input is List) {
    if (input.isNotEmpty && input.every((e) => e is int)) {
      return LumenPdfBytes(Uint8List.fromList(input.cast<int>()));
    }
    if (input.length == 1) return _resolve(input.first, depth + 1);
    throw const LumenPdfException('Expected one document, got a list.');
  }
  if (input is Map) return _resolveMap(input, depth);
  final path = pathOfFile(input);
  if (path != null) return LumenPdfFile(path);
  throw LumenPdfException(
    input == null
        ? 'No document was provided.'
        : 'Unsupported source type: ${input.runtimeType}.',
  );
}

LumenPdfSource _resolveMap(Map<Object?, Object?> map, int depth) {
  final normalized = <String, Object?>{
    for (final e in map.entries)
      '${e.key}'.toLowerCase().replaceAll(RegExp('[_-]'), ''): e.value,
  };
  for (final key in _jsonKeys) {
    final value = normalized[key];
    if (value == null || value == '') continue;
    return _resolve(value, depth + 1);
  }
  throw LumenPdfException(
    'No PDF found in the response. Keys: ${map.keys.join(', ')}.',
  );
}

LumenPdfSource _resolveString(String value, int depth) {
  if (value.isEmpty) throw const LumenPdfException('The source is empty.');
  final lower = value
      .substring(0, value.length < 8 ? value.length : 8)
      .toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    final url = Uri.tryParse(value) ?? Uri.tryParse(Uri.encodeFull(value));
    if (url == null) {
      throw const LumenPdfException('The URL is not valid.');
    }
    return LumenPdfUrl(url);
  }
  if (lower.startsWith('data:')) {
    final comma = value.indexOf(',');
    if (comma < 0 || !value.substring(0, comma).endsWith(';base64')) {
      throw const LumenPdfException('Only base64 data URIs are supported.');
    }
    return _decodeBase64(value.substring(comma + 1));
  }
  if (lower.startsWith('asset:')) {
    return LumenPdfAsset(value.substring(6).replaceFirst(RegExp('^/+'), ''));
  }
  if (value.startsWith('assets/')) return LumenPdfAsset(value);
  if (lower.startsWith('file://')) {
    return LumenPdfFile(Uri.parse(value).toFilePath());
  }
  if (value.startsWith('{') || value.startsWith('[')) {
    Object? json;
    try {
      json = jsonDecode(value);
    } on FormatException {
      throw const LumenPdfException('The JSON could not be read.');
    }
    return _resolve(json, depth + 1);
  }
  // "%PDF" in base64.
  if (value.startsWith('JVBER')) return _decodeBase64(value);
  if (value.startsWith('%PDF')) {
    throw const LumenPdfException(
      'The PDF was decoded as text, which corrupts it. Request the API '
      'response as bytes.',
    );
  }
  if (value.startsWith('/') ||
      RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(value) ||
      value.toLowerCase().endsWith('.pdf')) {
    return LumenPdfFile(value);
  }
  throw const LumenPdfException(
    'Could not tell what this source is. Use a URL, path, asset or base64.',
  );
}

LumenPdfBytes _decodeBase64(String value) {
  try {
    return LumenPdfBytes(
      base64.decode(base64.normalize(value.replaceAll(RegExp(r'\s'), ''))),
    );
  } on FormatException {
    throw const LumenPdfException('The base64 data is not valid.');
  }
}
