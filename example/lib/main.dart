import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lumen_pdf/lumen_pdf.dart';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Lumen PDF',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xFF5C2161)),
    darkTheme: ThemeData(
      colorSchemeSeed: const Color(0xFF5C2161),
      brightness: Brightness.dark,
    ),
    home: const HomePage(),
  );
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  static const _url =
      'https://mozilla.github.io/pdf.js/web/compressed.tracemonkey-pldi-09.pdf';

  Future<Map<String, Object?>> _fakeApi() async {
    final data = await rootBundle.load('assets/sample.pdf');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    return {
      'success': true,
      'data': {'base64': base64.encode(data.buffer.asUint8List())},
    };
  }

  @override
  Widget build(BuildContext context) {
    final examples = <(IconData, String, String, Object)>[
      (
        Icons.folder_zip_outlined,
        'From assets',
        'Bundled file',
        'assets/sample.pdf',
      ),
      (Icons.link_rounded, 'From a URL', 'Download with progress', _url),
      (Icons.api_rounded, 'From an API', 'JSON with base64', _fakeApi),
      (
        Icons.error_outline_rounded,
        'A broken link',
        'Error and retry',
        'https://mozilla.github.io/pdf.js/missing.pdf',
      ),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Lumen PDF')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          for (final (icon, title, subtitle, source) in examples)
            Card(
              child: ListTile(
                leading: Icon(icon),
                title: Text(title),
                subtitle: Text(subtitle),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => LumenPdf.open(context, source, title: title),
              ),
            ),
        ],
      ),
    );
  }
}
