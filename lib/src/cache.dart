import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'platform_stub.dart' if (dart.library.io) 'platform_io.dart';

/// Downloaded documents, kept in memory and optionally on disk.
abstract final class LumenPdfCache {
  /// Most bytes held in memory before the oldest documents are dropped.
  static int maxMemoryBytes = 50 * 1024 * 1024;

  static final _memory = <String, Uint8List>{};

  /// Removes every cached document from memory and disk.
  static Future<void> clear() async {
    _memory.clear();
    await clearDisk();
  }

  /// Key for a download. Headers are included, so one user's authorised
  /// document is never served to a request made with another token.
  static String keyFor(Uri url, Map<String, String>? headers) {
    final sorted = (headers ?? const {}).entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return sha256
        .convert(
          utf8.encode(
            jsonEncode([
              '$url',
              for (final e in sorted) [e.key, e.value],
            ]),
          ),
        )
        .toString();
  }

  /// Cache key for a caller supplied name.
  static String keyForName(String name) =>
      sha256.convert(utf8.encode('name:$name')).toString();

  /// Returns the cached bytes for [key], if any.
  static Future<Uint8List?> read(String key, {required bool disk}) async {
    final hit = _memory.remove(key);
    if (hit != null) return _memory[key] = hit;
    if (!disk) return null;
    final stored = await readDisk(key);
    if (stored != null) _remember(key, stored);
    return stored;
  }

  /// Stores [bytes] under [key].
  static Future<void> write(
    String key,
    Uint8List bytes, {
    required bool disk,
  }) async {
    _remember(key, bytes);
    if (disk) await writeDisk(key, bytes);
  }

  static void _remember(String key, Uint8List bytes) {
    _memory.remove(key);
    if (bytes.length > maxMemoryBytes) return;
    _memory[key] = bytes;
    var total = _memory.values.fold(0, (sum, b) => sum + b.length);
    while (total > maxMemoryBytes) {
      total -= _memory.remove(_memory.keys.first)!.length;
    }
  }
}
