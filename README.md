# lumen_pdf

A Flutter PDF viewer that opens whatever you give it. Pass a URL, a file, an
asset, bytes, base64 or your API's response, and get a finished viewer.

```dart
LumenPdf('https://example.com/invoice.pdf')
```

Or push it full screen in one line:

```dart
LumenPdf.open(context, source, title: 'Invoice');
```

## What you can pass

| You have | Pass |
| --- | --- |
| A link | `'https://…'` or a `Uri` |
| A local file | a path, `file://…` or a `File` |
| A bundled asset | `'assets/a.pdf'` or `'asset:docs/a.pdf'` |
| Bytes | a `Uint8List` or `List<int>` |
| Base64 | the string, or a `data:application/pdf;base64,…` URI |
| An API response | the `Map` or JSON string |
| An API call | a function: `() => api.fetchInvoice()` |

API responses are searched for the usual keys (`url`, `pdfUrl`, `file_url`,
`base64`, `data`, `result` and so on), including nested ones. A URL that
answers with such JSON is followed too.

With Dio or `http`, ask for bytes (`ResponseType.bytes`, `response.bodyBytes`).
A PDF decoded as text is corrupted.

## What is included

- Floating toolbar with zoom, page counter and go to page
- Page thumbnails and table of contents
- Text search with highlighted matches, and text selection
- Night mode
- Download progress, clear error messages and retry
- Password prompt for protected documents
- Light and dark themes taken from your `ColorScheme`
- Translatable labels through `LumenPdfStrings`

## Options

```dart
LumenPdf(
  'https://api.example.com/invoices/42',
  headers: {'Authorization': 'Bearer $token'},
  diskCache: true,
  password: 'secret',
  initialPage: 3,
  onShare: (bytes, fileName) {}, // shows a share button
  onPageChanged: (page) {},
  onDocumentReady: (pageCount) {},
  onError: (error) {},
);
```

A new loader function does not reload by itself. Give the widget a new `key`
to run it again.

## Caching and privacy

Downloads are kept in memory, keyed by URL and headers. `diskCache: true` also
keeps them on the device, without checking the server again. Call
`LumenPdfCache.clear()` when your user signs out. If you set `cacheKey`, make it
unique per user for private documents.

Headers are forwarded from a JSON response only to the same host. A server
response cannot make the app open a local file or asset. Web links inside a
document are confirmed with the user first.

## Setup

Android needs internet permission in `AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

macOS needs `com.apple.security.network.client` in both entitlement files.

On the web, local files are not available and the server must allow your origin
(CORS).

## Limits

The whole document is downloaded before it is shown, so very large files take
memory and time. Rendering is by [pdfrx](https://pub.dev/packages/pdfrx): 3.x on Flutter 3.50 and newer, 2.x on older versions.
