import 'dart:typed_data';

import 'source.dart';

/// Path of [input] if it is a `dart:io` file.
String? pathOfFile(Object? input) => null;

Future<Uint8List> readLocalFile(String path) async =>
    throw const LumenPdfException('Local files are not available on the web.');

Future<Uint8List?> readDisk(String key) async => null;

Future<void> writeDisk(String key, Uint8List bytes) async {}

Future<void> clearDisk() async {}
