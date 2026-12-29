import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'source.dart';

/// Path of [input] if it is a `dart:io` file.
String? pathOfFile(Object? input) => input is File ? input.path : null;

Future<Uint8List> readLocalFile(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    throw const LumenPdfException('The file does not exist.');
  }
  return file.readAsBytes();
}

Future<Directory> _cacheDir() async =>
    Directory('${(await getApplicationCacheDirectory()).path}/lumen_pdf');

// Disk caching is best effort: a failure must never stop a document opening.
Future<Uint8List?> readDisk(String key) async {
  try {
    final file = File('${(await _cacheDir()).path}/$key.pdf');
    return await file.exists() ? await file.readAsBytes() : null;
  } catch (_) {
    return null;
  }
}

Future<void> writeDisk(String key, Uint8List bytes) async {
  try {
    final dir = await (await _cacheDir()).create(recursive: true);
    final part = File('${dir.path}/$key.part');
    await part.writeAsBytes(bytes, flush: true);
    await part.rename('${dir.path}/$key.pdf');
  } catch (_) {}
}

Future<void> clearDisk() async {
  try {
    final dir = await _cacheDir();
    if (await dir.exists()) await dir.delete(recursive: true);
  } catch (_) {}
}
