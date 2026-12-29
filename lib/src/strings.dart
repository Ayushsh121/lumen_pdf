/// Every label the viewer shows. Pass your own to translate it.
class LumenPdfStrings {
  /// Creates the labels, in English by default.
  const LumenPdfStrings({
    this.document = 'Document',
    this.loading = 'Opening document…',
    this.errorTitle = 'Couldn’t open this PDF',
    this.retry = 'Try again',
    this.search = 'Search',
    this.searchHint = 'Search in document',
    this.noMatches = 'No matches',
    this.previous = 'Previous',
    this.next = 'Next',
    this.close = 'Close',
    this.pages = 'Pages',
    this.contents = 'Contents',
    this.nightMode = 'Night mode',
    this.zoomIn = 'Zoom in',
    this.zoomOut = 'Zoom out',
    this.goToPage = 'Go to page',
    this.go = 'Go',
    this.cancel = 'Cancel',
    this.share = 'Share',
    this.password = 'Password',
    this.passwordTitle = 'This PDF is protected',
    this.open = 'Open',
    this.openLink = 'Open this link?',
  });

  final String document;
  final String loading;
  final String errorTitle;
  final String retry;
  final String search;
  final String searchHint;
  final String noMatches;
  final String previous;
  final String next;
  final String close;
  final String pages;
  final String contents;
  final String nightMode;
  final String zoomIn;
  final String zoomOut;
  final String goToPage;
  final String go;
  final String cancel;
  final String share;
  final String password;
  final String passwordTitle;
  final String open;
  final String openLink;
}
