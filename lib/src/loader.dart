import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'cache.dart';
import 'platform_stub.dart' if (dart.library.io) 'platform_io.dart';
import 'source.dart';

/// A loaded document.
class LoadedPdf {
  LoadedPdf(this.bytes, this.name);

  final Uint8List bytes;
  final String? name;
}

/// Turns any supported input into PDF bytes.
class PdfLoader {
  PdfLoader({
    this.headers,
    this.client,
    this.diskCache = false,
    this.cacheKey,
    this.timeout = const Duration(seconds: 30),
    this.onProgress,
    this.isCancelled,
  });

  final Map<String, String>? headers;
  final http.Client? client;
  final bool diskCache;
  final String? cacheKey;

  /// Longest silence allowed while connecting or downloading.
  final Duration timeout;

  /// Called with 0..1, or null when the size is unknown.
  final void Function(double? progress)? onProgress;
  final bool Function()? isCancelled;

  Future<LoadedPdf> load(Object? input) async {
    var value = input;
    if (value is Future<Object?> Function()) value = await value();
    if (value is Future) value = await value;
    return _load(LumenPdfSource.from(value), headers, 0);
  }

  Future<LoadedPdf> _load(
    LumenPdfSource source,
    Map<String, String>? headers,
    int hops,
  ) async {
    switch (source) {
      case LumenPdfBytes(:final bytes):
        return LoadedPdf(_checked(bytes), null);
      case LumenPdfAsset(:final name):
        final data = await rootBundle.load(name);
        return LoadedPdf(
          _checked(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          ),
          _fileName(name),
        );
      case LumenPdfFile(:final path):
        return LoadedPdf(_checked(await readLocalFile(path)), _fileName(path));
      case LumenPdfUrl(:final url):
        return _download(url, headers, hops);
    }
  }

  Future<LoadedPdf> _download(
    Uri url,
    Map<String, String>? headers,
    int hops,
  ) async {
    final name = _fileName(url.path);
    final key = cacheKey != null
        ? LumenPdfCache.keyForName(cacheKey!)
        : LumenPdfCache.keyFor(url, headers);
    final cached = await LumenPdfCache.read(key, disk: diskCache);
    if (cached != null) return LoadedPdf(cached, name);

    final used = client ?? http.Client();
    try {
      final request = http.Request('GET', url);
      if (headers != null) request.headers.addAll(headers);
      final response = await used.send(request).timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw LumenPdfException(
          'The server answered ${response.statusCode}.',
          statusCode: response.statusCode,
        );
      }
      final total = response.contentLength;
      final builder = BytesBuilder(copy: false);
      onProgress?.call(total == null || total == 0 ? null : 0);
      await for (final chunk in response.stream.timeout(timeout)) {
        if (isCancelled?.call() ?? false) {
          throw const LumenPdfException('Cancelled.');
        }
        builder.add(chunk);
        if (total != null && total > 0) {
          onProgress?.call((builder.length / total).clamp(0.0, 1.0));
        }
      }
      final bytes = builder.takeBytes();

      // The endpoint may describe the document instead of being it.
      final described = isPdf(bytes) ? null : _json(bytes);
      if (described != null && hops < 2) {
        var next = LumenPdfSource.from(described);
        if (next is LumenPdfFile && next.path.startsWith('/')) {
          next = LumenPdfUrl(url.resolve(next.path));
        }
        // A server must not be able to make the app read local data.
        if (next is LumenPdfFile || next is LumenPdfAsset) {
          throw const LumenPdfException(
            'The server pointed at a local file, which is not allowed.',
          );
        }
        // Never forward credentials to a different host.
        final forward = next is LumenPdfUrl && _sameOrigin(url, next.url)
            ? headers
            : null;
        final inner = await _load(next, forward, hops + 1);
        return LoadedPdf(inner.bytes, inner.name ?? name);
      }

      _checked(bytes);
      await LumenPdfCache.write(key, bytes, disk: diskCache);
      return LoadedPdf(bytes, name);
    } on TimeoutException {
      throw const LumenPdfException('The connection timed out.');
    } on http.ClientException {
      throw const LumenPdfException(
        'Could not reach the server. Check your connection.',
      );
    } finally {
      if (client == null) used.close();
    }
  }

  static bool _sameOrigin(Uri a, Uri b) =>
      a.scheme == b.scheme && a.host == b.host && a.port == b.port;

  static Object? _json(Uint8List bytes) {
    try {
      final text = utf8.decode(bytes).trim();
      if (!text.startsWith('{') && !text.startsWith('[')) return null;
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  /// Whether [bytes] carry the `%PDF` marker, which the spec allows anywhere
  /// in the first kilobyte.
  static bool isPdf(Uint8List bytes) {
    final end = bytes.length < 1024 ? bytes.length : 1024;
    for (var i = 0; i + 3 < end; i++) {
      if (bytes[i] == 0x25 &&
          bytes[i + 1] == 0x50 &&
          bytes[i + 2] == 0x44 &&
          bytes[i + 3] == 0x46) {
        return true;
      }
    }
    return false;
  }

  static Uint8List _checked(Uint8List bytes) {
    if (!isPdf(bytes)) {
      throw const LumenPdfException('This is not a PDF document.');
    }
    return bytes;
  }

  static String? _fileName(String path) {
    final last = path.split(RegExp(r'[\\/]')).last;
    if (!last.toLowerCase().endsWith('.pdf')) return null;
    try {
      return Uri.decodeComponent(last);
    } on ArgumentError {
      return last;
    }
  }
}
