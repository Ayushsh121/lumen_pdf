import 'package:flutter/foundation.dart';
// Kept so apps that still use Flutter's own material library can pass their
// ThemeData. package:material_ui has separate types.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';

import 'loader.dart';
import 'source.dart';
import 'strings.dart';
import 'widgets.dart';

// Inverts lightness while keeping hues roughly where they were.
const _nightFilter = ColorFilter.matrix(<double>[
  0.333, -0.667, -0.667, 0, 255, //
  -0.667, 0.333, -0.667, 0, 255,
  -0.667, -0.667, 0.333, 0, 255,
  0, 0, 0, 1, 0,
]);

/// A complete PDF viewer for any kind of source.
///
/// ```dart
/// LumenPdf('https://example.com/file.pdf')
/// ```
class LumenPdf extends StatefulWidget {
  /// Shows [source]. See [LumenPdfSource.from] for what is accepted; a
  /// function returning a future of any of those also works.
  const LumenPdf(
    this.source, {
    super.key,
    this.title,
    this.headers,
    this.password,
    this.initialPage = 1,
    this.controller,
    this.showAppBar = true,
    this.showToolbar = true,
    this.enableSearch = true,
    this.enableTextSelection = true,
    this.diskCache = false,
    this.cacheKey,
    this.timeout = const Duration(seconds: 30),
    this.httpClient,
    this.actions = const [],
    this.onShare,
    this.onPageChanged,
    this.onDocumentReady,
    this.onError,
    this.onLinkTap,
    this.strings = const LumenPdfStrings(),
  });

  /// The document: URL, path, asset, bytes, base64, API response or loader.
  ///
  /// A new loader function does not reload on its own. Change the widget's
  /// [key] to run it again.
  final Object? source;

  /// Heading in the app bar. Defaults to the file name.
  final String? title;

  /// Sent with downloads, for example `Authorization`.
  final Map<String, String>? headers;

  /// Password for a protected document. The user is asked when it is wrong
  /// or missing.
  final String? password;

  /// Page shown first, counting from 1.
  final int initialPage;

  /// Drive the viewer from your own code.
  final PdfViewerController? controller;

  /// Whether to show the top bar.
  final bool showAppBar;

  /// Whether to show the floating toolbar.
  final bool showToolbar;

  /// Whether to offer text search.
  final bool enableSearch;

  /// Whether text can be selected and copied.
  final bool enableTextSelection;

  /// Keep downloads on disk for later launches. Cached files are not checked
  /// against the server again.
  final bool diskCache;

  /// Cache under this name instead of URL and headers. Useful for signed URLs.
  /// Make it unique per user if the document is private.
  final String? cacheKey;

  /// Longest silence allowed while downloading.
  final Duration timeout;

  /// Your own client, for interceptors or certificate pinning.
  final http.Client? httpClient;

  /// Extra app bar buttons.
  final List<Widget> actions;

  /// Shows a share button and receives the document.
  final void Function(Uint8List bytes, String? fileName)? onShare;

  /// Called when the visible page changes.
  final void Function(int page)? onPageChanged;

  /// Called once the document is on screen.
  final void Function(int pageCount)? onDocumentReady;

  /// Called when the document cannot be opened.
  final void Function(Object error)? onError;

  /// Handles web links. Without it the user is asked, then the link opens.
  final void Function(Uri url)? onLinkTap;

  /// Labels, for translation.
  final LumenPdfStrings strings;

  /// Pushes a full screen viewer.
  static Future<void> open(
    BuildContext context,
    Object? source, {
    String? title,
    Map<String, String>? headers,
    String? password,
    bool diskCache = false,
    LumenPdfStrings strings = const LumenPdfStrings(),
    void Function(Uint8List bytes, String? fileName)? onShare,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => LumenPdf(
        source,
        title: title,
        headers: headers,
        password: password,
        diskCache: diskCache,
        strings: strings,
        onShare: onShare,
      ),
    ),
  );

  @override
  State<LumenPdf> createState() => _LumenPdfState();
}

class _LumenPdfState extends State<LumenPdf> {
  late PdfViewerController _controller;
  PdfTextSearcher? _searcher;
  final _query = TextEditingController();
  final _queryFocus = FocusNode();

  LoadedPdf? _pdf;
  Object? _error;
  double? _progress;
  int _generation = 0;

  PdfDocument? _document;
  List<PdfOutlineNode> _outline = const [];
  int _page = 1;
  bool _chrome = true;
  bool _searching = false;
  bool _night = false;
  bool _passwordTried = false;

  LumenPdfStrings get _s => widget.strings;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? PdfViewerController();
    _load();
  }

  @override
  void didUpdateWidget(LumenPdf old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _controller = widget.controller ?? PdfViewerController();
      _disposeSearcher();
    }
    if (!_sameSource(old.source, widget.source) ||
        !mapEquals(old.headers, widget.headers)) {
      _load();
    }
  }

  // Sources are often built inline, so compare by value where it is cheap.
  static bool _sameSource(Object? a, Object? b) {
    if (identical(a, b) || a == b) return true;
    if (a is Function && b is Function) return true;
    if (a is Uint8List && b is Uint8List) return listEquals(a, b);
    if (a is Map && b is Map) return mapEquals(a, b);
    return false;
  }

  @override
  void dispose() {
    _generation++;
    _disposeSearcher();
    _query.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  void _disposeSearcher() {
    _searcher?.removeListener(_refresh);
    _searcher?.dispose();
    _searcher = null;
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final generation = ++_generation;
    bool stale() => !mounted || generation != _generation;
    _disposeSearcher();
    _query.clear();
    setState(() {
      _pdf = null;
      _document = null;
      _outline = const [];
      _error = null;
      _progress = null;
      _searching = false;
      _passwordTried = false;
      _page = widget.initialPage;
    });
    try {
      final pdf = await PdfLoader(
        headers: widget.headers,
        client: widget.httpClient,
        diskCache: widget.diskCache,
        cacheKey: widget.cacheKey,
        timeout: widget.timeout,
        isCancelled: stale,
        onProgress: (value) {
          if (stale()) return;
          // One rebuild per percent is plenty.
          if (value == null ||
              _progress == null ||
              value == 1 ||
              value - _progress! >= 0.01) {
            setState(() => _progress = value);
          }
        },
      ).load(widget.source);
      if (!stale()) setState(() => _pdf = pdf);
    } catch (error) {
      if (stale()) return;
      setState(() => _error = error);
      widget.onError?.call(error);
    }
  }

  Future<String?> _askPassword() async {
    if (!_passwordTried && widget.password != null) {
      _passwordTried = true;
      return widget.password;
    }
    if (!mounted) return null;
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => InputDialog(
        title: _s.passwordTitle,
        label: _s.password,
        confirm: _s.open,
        cancel: _s.cancel,
        obscure: true,
      ),
    );
  }

  Future<void> _onReady(
    PdfDocument document,
    PdfViewerController controller,
  ) async {
    final generation = _generation;
    _disposeSearcher();
    _searcher = PdfTextSearcher(controller)..addListener(_refresh);
    setState(() {
      _document = document;
      _page = controller.pageNumber ?? _page;
    });
    widget.onDocumentReady?.call(document.pages.length);
    final outline = await document.loadOutline();
    if (mounted && generation == _generation) {
      setState(() => _outline = outline);
    }
  }

  Future<void> _openLink(PdfLink link) async {
    if (link.dest != null) {
      await _controller.goToDest(link.dest);
      return;
    }
    final url = link.url;
    if (url == null) return;
    if (widget.onLinkTap != null) {
      widget.onLinkTap!(url);
      return;
    }
    // Documents are untrusted: only everyday schemes, and only after a yes.
    if (!const {'http', 'https', 'mailto', 'tel'}.contains(url.scheme)) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_s.openLink),
        content: Text('$url'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(_s.open),
          ),
        ],
      ),
    );
    if (yes == true) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<T?> _sheet<T>(String title, Widget body) => showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          Expanded(child: body),
        ],
      ),
    ),
  );

  Future<void> _showPages() async {
    final page = await _sheet<int>(
      _s.pages,
      ThumbnailSheet(document: _document!, current: _page),
    );
    if (page != null && mounted) {
      await _controller.goToPage(pageNumber: page);
    }
  }

  Future<void> _showContents() async {
    final dest = await _sheet<PdfDest>(
      _s.contents,
      OutlineSheet(outline: _outline),
    );
    if (dest != null && mounted) await _controller.goToDest(dest);
  }

  Future<void> _jump() async {
    final count = _document!.pages.length;
    final text = await showDialog<String>(
      context: context,
      builder: (_) => InputDialog(
        title: _s.goToPage,
        label: '1 – $count',
        confirm: _s.go,
        cancel: _s.cancel,
        keyboardType: TextInputType.number,
      ),
    );
    final page = int.tryParse(text?.trim() ?? '');
    if (page != null && mounted) {
      await _controller.goToPage(pageNumber: page.clamp(1, count));
    }
  }

  void _zoom(double factor) => _controller.setZoom(
    _controller.centerPosition,
    _controller.currentZoom * factor,
  );

  void _openSearch() {
    setState(() => _searching = true);
    // The page view may hold focus, which autofocus would not take over.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searching) _queryFocus.requestFocus();
    });
  }

  void _closeSearch() {
    _searcher?.resetTextSearch();
    _query.clear();
    setState(() => _searching = false);
  }

  PreferredSizeWidget _appBar(BuildContext context) {
    final ready = _document != null;
    if (_searching) {
      final searcher = _searcher!;
      final matches = searcher.matches.length;
      final status = _query.text.isEmpty
          ? ''
          : matches > 0
          ? '${(searcher.currentIndex ?? 0) + 1}/$matches'
          : searcher.isSearching
          ? '…'
          : _s.noMatches;
      return AppBar(
        leading: IconButton(
          tooltip: _s.close,
          icon: const Icon(Icons.close_rounded),
          onPressed: _closeSearch,
        ),
        titleSpacing: 0,
        title: TextField(
          controller: _query,
          focusNode: _queryFocus,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: _s.searchHint,
            border: InputBorder.none,
          ),
          onChanged: (text) {
            searcher.startTextSearch(text);
            setState(() {});
          },
          onSubmitted: (_) => searcher.goToNextMatch(),
        ),
        actions: [
          Center(child: Text(status)),
          IconButton(
            tooltip: _s.previous,
            icon: const Icon(Icons.keyboard_arrow_up_rounded),
            onPressed: matches > 0 ? searcher.goToPrevMatch : null,
          ),
          IconButton(
            tooltip: _s.next,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: matches > 0 ? searcher.goToNextMatch : null,
          ),
        ],
      );
    }
    return AppBar(
      title: Text(widget.title ?? _pdf?.name ?? _s.document),
      actions: [
        if (widget.enableSearch && ready)
          IconButton(
            tooltip: _s.search,
            icon: const Icon(Icons.search_rounded),
            onPressed: _openSearch,
          ),
        if (widget.onShare != null && _pdf != null)
          IconButton(
            tooltip: _s.share,
            icon: const Icon(Icons.ios_share_rounded),
            onPressed: () => widget.onShare!(_pdf!.bytes, _pdf!.name),
          ),
        ...widget.actions,
      ],
    );
  }

  Widget _toolbar(BuildContext context) {
    Widget button(
      IconData icon,
      String tooltip,
      VoidCallback onPressed, {
      bool selected = false,
    }) => IconButton(
      icon: Icon(icon),
      tooltip: tooltip,
      isSelected: selected,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
    );
    return Glass(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            button(Icons.grid_view_rounded, _s.pages, _showPages),
            if (_outline.isNotEmpty)
              button(Icons.toc_rounded, _s.contents, _showContents),
            button(Icons.remove_rounded, _s.zoomOut, () => _zoom(0.8)),
            Tooltip(
              message: _s.goToPage,
              child: TextButton(
                onPressed: _jump,
                // Page numbers read left to right in every language.
                child: Text(
                  '$_page / ${_document!.pages.length}',
                  textDirection: TextDirection.ltr,
                ),
              ),
            ),
            button(Icons.add_rounded, _s.zoomIn, () => _zoom(1.25)),
            button(
              _night ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
              _s.nightMode,
              () => setState(() => _night = !_night),
              selected: _night,
            ),
          ],
        ),
      ),
    );
  }

  Widget _viewer(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pdf = _pdf!;
    final background = scheme.surfaceContainerHighest;
    final viewer = PdfViewer.data(
      pdf.bytes,
      // pdfrx shares documents by name, so it must be unique per load.
      sourceName: 'lumen:${identityHashCode(this)}:$_generation',
      key: ValueKey(_generation),
      controller: _controller,
      initialPageNumber: widget.initialPage,
      passwordProvider: _askPassword,
      params: PdfViewerParams(
        // The night filter inverts the background too, so pre-invert it.
        backgroundColor: _night ? const Color(0xFFE6E6E6) : background,
        textSelectionParams: PdfTextSelectionParams(
          enabled: widget.enableTextSelection,
        ),
        linkHandlerParams: PdfLinkHandlerParams(onLinkTap: _openLink),
        pagePaintCallbacks: [
          (canvas, rect, page) =>
              _searcher?.pageTextMatchPaintCallback(canvas, rect, page),
        ],
        onViewerReady: _onReady,
        onPageChanged: (page) {
          if (page == null || !mounted || page == _page) return;
          setState(() => _page = page);
          widget.onPageChanged?.call(page);
        },
        onGeneralTap: (context, controller, details) {
          if (details.type != PdfViewerGeneralTapType.tap) return false;
          setState(() => _chrome = !_chrome);
          return false;
        },
        loadingBannerBuilder: (context, downloaded, total) =>
            LoadingView(strings: _s),
        errorBannerBuilder: (context, error, stack, ref) =>
            ErrorView(message: '$error', onRetry: _load, strings: _s),
        onDocumentLoadFinished: (ref, succeeded) {
          if (succeeded) return;
          final error = ref.resolveListenable().error;
          if (error != null) widget.onError?.call(error);
        },
      ),
    );
    return ColorFiltered(
      colorFilter: _night
          ? _nightFilter
          : const ColorFilter.mode(Colors.transparent, BlendMode.dst),
      child: viewer,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_error != null) {
      body = ErrorView(message: '$_error', onRetry: _load, strings: _s);
    } else if (_pdf == null) {
      body = LoadingView(progress: _progress, strings: _s);
    } else {
      body = _viewer(context);
    }
    final scaffold = Scaffold(
      appBar: widget.showAppBar || _searching ? _appBar(context) : null,
      body: Stack(
        children: [
          Positioned.fill(child: body),
          if (widget.showToolbar && _document != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: SafeArea(
                child: IgnorePointer(
                  ignoring: !_chrome,
                  child: AnimatedSlide(
                    offset: _chrome ? Offset.zero : const Offset(0, 1.6),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: _chrome ? 1 : 0,
                      duration: const Duration(milliseconds: 220),
                      child: Center(child: _toolbar(context)),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    // Back closes the search first, then leaves the viewer.
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeSearch();
      },
      child: scaffold,
    );
  }
}
