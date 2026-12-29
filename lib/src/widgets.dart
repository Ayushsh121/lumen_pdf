import 'dart:ui';

// Kept so apps that still use Flutter's own material library can pass their
// ThemeData. package:material_ui has separate types.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import 'strings.dart';

/// Frosted floating surface used by the toolbar.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(28);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 24,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Material(
            color: scheme.surface.withValues(alpha: 0.82),
            shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(color: scheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown while the document is fetched.
class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.progress, required this.strings});

  final double? progress;
  final LumenPdfStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 88,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 5,
                    strokeCap: StrokeCap.round,
                    backgroundColor: theme.colorScheme.outlineVariant,
                  ),
                ),
                progress == null
                    ? Icon(
                        Icons.picture_as_pdf_rounded,
                        color: theme.colorScheme.primary,
                      )
                    : Text(
                        '${(progress! * 100).round()}%',
                        style: theme.textTheme.titleMedium,
                      ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(strings.loading, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}

/// Shown when the document cannot be opened.
class ErrorView extends StatelessWidget {
  const ErrorView({
    super.key,
    required this.message,
    required this.onRetry,
    required this.strings,
  });

  final String message;
  final VoidCallback onRetry;
  final LumenPdfStrings strings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 40,
              backgroundColor: theme.colorScheme.errorContainer,
              child: Icon(
                Icons.description_outlined,
                size: 36,
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              strings.errorTitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(strings.retry),
            ),
          ],
        ),
      ),
    );
  }
}

/// Grid of page thumbnails. Pops with the chosen page number.
class ThumbnailSheet extends StatelessWidget {
  const ThumbnailSheet({
    super.key,
    required this.document,
    required this.current,
  });

  final PdfDocument document;
  final int current;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 140,
        childAspectRatio: 0.66,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: document.pages.length,
      itemBuilder: (context, index) {
        final page = index + 1;
        return Semantics(
          button: true,
          label: '$page',
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => Navigator.pop(context, page),
            child: Column(
              children: [
                Expanded(
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: page == current
                            ? scheme.primary
                            : scheme.outlineVariant,
                        width: page == current ? 3 : 1,
                      ),
                    ),
                    child: PdfPageView(
                      document: document,
                      pageNumber: page,
                      maximumDpi: 72,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                ExcludeSemantics(child: Text('$page')),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Table of contents. Pops with the chosen destination.
class OutlineSheet extends StatelessWidget {
  const OutlineSheet({super.key, required this.outline});

  final List<PdfOutlineNode> outline;

  @override
  Widget build(BuildContext context) {
    final rows = <(PdfOutlineNode, int)>[];
    void add(List<PdfOutlineNode> nodes, int depth) {
      for (final node in nodes) {
        rows.add((node, depth));
        add(node.children, depth + 1);
      }
    }

    add(outline, 0);
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final (node, depth) = rows[index];
        return ListTile(
          contentPadding: EdgeInsetsDirectional.only(
            start: 20.0 + depth * 18,
            end: 20,
          ),
          title: Text(node.title, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: node.dest == null ? null : Text('${node.dest!.pageNumber}'),
          onTap: node.dest == null
              ? null
              : () => Navigator.pop(context, node.dest),
        );
      },
    );
  }
}

/// Asks for one line of text. Pops with it, or null when cancelled.
class InputDialog extends StatefulWidget {
  const InputDialog({
    super.key,
    required this.title,
    required this.label,
    required this.confirm,
    required this.cancel,
    this.obscure = false,
    this.keyboardType,
  });

  final String title;
  final String label;
  final String confirm;
  final String cancel;
  final bool obscure;
  final TextInputType? keyboardType;

  @override
  State<InputDialog> createState() => _InputDialogState();
}

class _InputDialogState extends State<InputDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _text.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _text,
      autofocus: true,
      obscureText: widget.obscure,
      keyboardType: widget.keyboardType,
      decoration: InputDecoration(labelText: widget.label),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(widget.cancel),
      ),
      FilledButton(onPressed: _submit, child: Text(widget.confirm)),
    ],
  );
}
