import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lumen_pdf/lumen_pdf.dart';
import 'package:lumen_pdf/src/loader.dart';

final pdf = Uint8List.fromList(utf8.encode('%PDF-1.7\n%%EOF'));
final pdf64 = base64.encode(pdf);

Matcher failsWith(String text) => throwsA(
  isA<LumenPdfException>().having((e) => e.message, 'message', contains(text)),
);

void main() {
  setUp(LumenPdfCache.clear);

  group('source detection', () {
    void check(Object input, Type type) =>
        expect(LumenPdfSource.from(input).runtimeType, type, reason: '$input');

    test('understands every supported kind', () {
      check('https://a.com/x.pdf', LumenPdfUrl);
      check('  HTTP://a.com/get?id=1 ', LumenPdfUrl);
      check(Uri.parse('https://a.com/x'), LumenPdfUrl);
      check('/var/mobile/doc.pdf', LumenPdfFile);
      check('file:///tmp/a.pdf', LumenPdfFile);
      check(r'C:\docs\a.pdf', LumenPdfFile);
      check('assets/a.pdf', LumenPdfAsset);
      check('asset:docs/a.pdf', LumenPdfAsset);
      check(pdf, LumenPdfBytes);
      check(pdf.toList(), LumenPdfBytes);
      check(pdf64, LumenPdfBytes);
      check('data:application/pdf;base64,$pdf64', LumenPdfBytes);
    });

    test('reads API responses', () {
      check({'url': 'https://a.com/x.pdf'}, LumenPdfUrl);
      check({
        'success': true,
        'data': {'file_url': 'https://a.com/x'},
      }, LumenPdfUrl);
      check({
        'Data': {'Base64': pdf64},
      }, LumenPdfBytes);
      check({
        'result': [
          {'pdfUrl': 'https://a.com/x'},
        ],
      }, LumenPdfUrl);
      check('{"link":"https://a.com/x"}', LumenPdfUrl);
    });

    test('explains what is wrong', () {
      expect(() => LumenPdfSource.from(null), failsWith('No document'));
      expect(() => LumenPdfSource.from(''), failsWith('empty'));
      expect(() => LumenPdfSource.from({'id': 1}), failsWith('Keys: id'));
      expect(() => LumenPdfSource.from('hello'), failsWith('Could not tell'));
      expect(() => LumenPdfSource.from('%PDF-1.7'), failsWith('as bytes'));
      expect(() => LumenPdfSource.from(42), failsWith('Unsupported'));
    });
  });

  group('downloading', () {
    test('sends headers, reports progress and caches', () async {
      var calls = 0;
      final progress = <double?>[];
      final loader = PdfLoader(
        headers: {'Authorization': 'Bearer a'},
        onProgress: progress.add,
        client: MockClient((request) async {
          calls++;
          expect(request.headers['Authorization'], 'Bearer a');
          return http.Response.bytes(pdf, 200);
        }),
      );
      final first = await loader.load('https://a.com/report.pdf');
      await loader.load('https://a.com/report.pdf');
      expect(first.name, 'report.pdf');
      expect(first.bytes, pdf);
      expect(calls, 1);
      expect(progress.last, 1);
    });

    test('does not share the cache between tokens', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response.bytes(pdf, 200);
      });
      for (final token in ['a', 'b']) {
        await PdfLoader(
          client: client,
          headers: {'Authorization': token},
        ).load('https://a.com/x.pdf');
      }
      expect(calls, 2);
    });

    test(
      'follows a JSON response, keeping the token on the same host only',
      () async {
        final seen = <String, String?>{};
        Future<void> run(String target) => PdfLoader(
          headers: {'Authorization': 'secret'},
          client: MockClient((request) async {
            seen[request.url.toString()] = request.headers['Authorization'];
            return request.url.path == '/api'
                ? http.Response(jsonEncode({'url': target}), 200)
                : http.Response.bytes(pdf, 200);
          }),
        ).load('https://a.com/api');

        await run('/files/x.pdf');
        expect(seen['https://a.com/files/x.pdf'], 'secret');
        await LumenPdfCache.clear();
        await run('https://cdn.example/x.pdf');
        expect(seen['https://cdn.example/x.pdf'], isNull);
      },
    );

    test('will not let a server open local data', () async {
      for (final target in [r'C:\secret.pdf', 'assets/secret.pdf']) {
        final loader = PdfLoader(
          client: MockClient(
            (_) async => http.Response(jsonEncode({'url': target}), 200),
          ),
        );
        await expectLater(
          loader.load('https://a.com/api'),
          failsWith('not allowed'),
        );
      }
    });

    test('rejects errors and non PDF bodies', () async {
      Future<Object?> load(http.Response response) => PdfLoader(
        client: MockClient((_) async => response),
      ).load('https://a.com/x.pdf');
      await expectLater(load(http.Response('no', 404)), failsWith('404'));
      await expectLater(
        load(http.Response('<html/>', 200)),
        failsWith('not a PDF'),
      );
    });

    test('times out', () async {
      final loader = PdfLoader(
        timeout: const Duration(milliseconds: 20),
        client: MockClient((_) => Completer<http.Response>().future),
      );
      await expectLater(
        loader.load('https://a.com/x.pdf'),
        failsWith('timed out'),
      );
    });

    test('runs a loader function', () async {
      final result = await PdfLoader().load(() async => {'base64': pdf64});
      expect(result.bytes, pdf);
    });
  });

  testWidgets('shows the reason and retries', (tester) async {
    var attempts = 0;
    final errors = <Object>[];
    await tester.pumpWidget(
      MaterialApp(
        home: LumenPdf(() async {
          attempts++;
          return null;
        }, onError: errors.add),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No document was provided.'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(errors, hasLength(2));
  });
}
