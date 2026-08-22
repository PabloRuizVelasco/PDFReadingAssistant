import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdfrx/pdfrx.dart';

import '../models/models.dart';
import '../providers.dart';
import '../services/ai_services.dart';
import '../widgets/assistant_sheet.dart';

class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({super.key, required this.document});

  final LibraryDocument document;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  final _controller = PdfViewerController();
  File? _file;
  String? _error;
  bool _loading = true;
  int _page = 1;
  List<HighlightItem> _highlights = [];
  String _selectedText = '';
  List<PdfPageTextRange> _selectedRanges = [];
  String? _conversationId;
  List<ChatMessage> _history = [];
  bool _noTextHint = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await pdfrxFlutterInitialize();
      final repo = ref.read(libraryRepositoryProvider);
      final file = await repo.ensureLocalPdf(widget.document);
      final highlights = await repo.listHighlights(widget.document.id);
      final conversationId = await repo.getOrCreateConversation(widget.document.id);
      final history = await repo.listMessages(conversationId);
      if (!mounted) return;
      setState(() {
        _file = file;
        _highlights = highlights;
        _conversationId = conversationId;
        _history = history;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  void _paintHighlights(ui.Canvas canvas, Rect pageRect, PdfPage page) {
    final paint = ui.Paint()..color = const Color(0x66FDE047);
    for (final highlight in _highlights) {
      if (highlight.page != page.pageNumber) continue;
      for (final rect in highlight.rects) {
        final pdfRect = PdfRect(rect.left, rect.top, rect.right, rect.bottom);
        canvas.drawRect(pdfRect.toRectInDocument(page: page, pageRect: pageRect), paint);
      }
    }
  }

  Future<void> _onSelection(PdfTextSelection selection) async {
    if (!selection.hasSelectedText) {
      if (mounted) {
        setState(() {
          _selectedText = '';
          _selectedRanges = [];
        });
      }
      return;
    }
    final text = (await selection.getSelectedText()).trim();
    final ranges = await selection.getSelectedTextRanges();
    if (!mounted) return;
    setState(() {
      _selectedText = text;
      _selectedRanges = ranges;
    });
  }

  Future<HighlightItem?> _saveHighlight() async {
    if (_selectedText.isEmpty || _selectedRanges.isEmpty) return null;
    final range = _selectedRanges.first;
    final rects = <HighlightRect>[];
    for (final selected in _selectedRanges) {
      for (final fragment in selected.enumerateFragmentBoundingRects()) {
        final b = fragment.bounds;
        rects.add(HighlightRect(left: b.left, top: b.top, right: b.right, bottom: b.bottom));
      }
    }
    final item = await ref.read(libraryRepositoryProvider).insertHighlight(
          documentId: widget.document.id,
          page: range.pageNumber,
          selectedText: _selectedText,
          startIndex: range.start,
          endIndex: range.end,
          rects: rects,
        );
    setState(() => _highlights = [..._highlights, item]);
    return item;
  }

  Future<void> _openAssistant({required String mode, String? question}) async {
    if (_selectedText.isEmpty) return;
    if (widget.document.hasNoText || widget.document.ingestStatus != 'ready') {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.document.hasNoText
                ? 'This PDF has no selectable text, so the assistant cannot use it yet.'
                : 'This book is still indexing. Try again when status is Ready for AI.',
          ),
        ),
      );
    }
    final highlight = await _saveHighlight();
    final conversationId = _conversationId;
    if (conversationId == null) return;
    final request = AskRequest(
      documentId: widget.document.id,
      conversationId: conversationId,
      mode: mode,
      highlightText: _selectedText,
      page: highlight?.page ?? _page,
      highlightId: highlight?.id,
      question: question,
    );
    final stream = ref.read(aiServiceProvider).ask(request);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => AssistantSheet(
        title: mode == 'define'
            ? 'Definition'
            : mode == 'meaning'
                ? 'Meaning'
                : 'Ask about this',
        selection: _selectedText,
        history: _history,
        initialStream: stream,
        onAsk: (followUp) {
          return ref.read(aiServiceProvider).ask(
                AskRequest(
                  documentId: widget.document.id,
                  conversationId: conversationId,
                  mode: 'ask',
                  highlightText: _selectedText,
                  page: highlight?.page ?? _page,
                  highlightId: highlight?.id,
                  question: followUp,
                ),
              );
        },
      ),
    );
    final history = await ref.read(libraryRepositoryProvider).listMessages(conversationId);
    if (mounted) setState(() => _history = history);
  }

  Future<void> _openChat() async {
    final conversationId = _conversationId;
    if (conversationId == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => AssistantSheet(
        title: 'Assistant',
        selection: _selectedText.isEmpty ? 'Ask about the whole book.' : _selectedText,
        history: _history,
        initialStream: null,
        onAsk: (question) {
          return ref.read(aiServiceProvider).ask(
                AskRequest(
                  documentId: widget.document.id,
                  conversationId: conversationId,
                  mode: 'ask',
                  highlightText: _selectedText.isEmpty ? '(no highlight)' : _selectedText,
                  page: _page,
                  question: question,
                ),
              );
        },
      ),
    );
    final history = await ref.read(libraryRepositoryProvider).listMessages(conversationId);
    if (mounted) setState(() => _history = history);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.document.title),
        actions: [
          IconButton(
            tooltip: 'Previous page',
            onPressed: !_controller.isReady || _page <= 1
                ? null
                : () => _controller.goToPage(pageNumber: _page - 1),
            icon: const Icon(Icons.chevron_left),
          ),
          Center(child: Text('$_page / ${widget.document.pageCount}')),
          IconButton(
            tooltip: 'Next page',
            onPressed: !_controller.isReady || _page >= widget.document.pageCount
                ? null
                : () => _controller.goToPage(pageNumber: _page + 1),
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: 'Highlights',
            onPressed: _showHighlights,
            icon: const Icon(Icons.highlight_alt),
          ),
          IconButton(
            tooltip: 'Assistant',
            onPressed: _openChat,
            icon: const Icon(Icons.auto_awesome),
          ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(child: Text(_error!));
    }
    final file = _file;
    if (file == null) {
      return const Center(child: Text('Missing file'));
    }
    return Column(
      children: [
        if (_noTextHint)
          MaterialBanner(
            content: const Text('This page has no selectable text (it may be a scan).'),
            actions: [
              TextButton(onPressed: () => setState(() => _noTextHint = false), child: const Text('Dismiss')),
            ],
          ),
        if (_selectedText.isNotEmpty)
          Material(
            elevation: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: () async {
                      await _saveHighlight();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Highlight saved')),
                        );
                      }
                    },
                    icon: const Icon(Icons.highlight),
                    label: const Text('Highlight'),
                  ),
                  TextButton(onPressed: () => _openAssistant(mode: 'define'), child: const Text('Define')),
                  TextButton(onPressed: () => _openAssistant(mode: 'meaning'), child: const Text('Meaning')),
                  FilledButton(onPressed: () => _openAssistant(mode: 'ask'), child: const Text('Ask…')),
                ],
              ),
            ),
          ),
        Expanded(
          child: PdfViewer.file(
            file.path,
            controller: _controller,
            params: PdfViewerParams(
              backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              scrollHorizontallyByMouseWheel: true,
              pagePaintCallbacks: [_paintHighlights],
              onPageChanged: (page) => setState(() => _page = page ?? 1),
              onViewerReady: (document, controller) async {
                if (mounted) setState(() {});
                if (document.pages.isEmpty) return;
                final text = await document.pages.first.loadStructuredText();
                if (mounted && text.fullText.trim().isEmpty) {
                  setState(() => _noTextHint = true);
                }
              },
              layoutPages: (pages, params) {
                final height = pages.fold(0.0, (prev, page) => max(prev, page.height)) + params.margin * 2;
                final pageLayouts = <Rect>[];
                var x = params.margin;
                for (final page in pages) {
                  pageLayouts.add(
                    Rect.fromLTWH(x, (height - page.height) / 2, page.width, page.height),
                  );
                  x += page.width + params.margin;
                }
                return PdfPageLayout(pageLayouts: pageLayouts, documentSize: Size(x, height));
              },
              textSelectionParams: PdfTextSelectionParams(
                enabled: true,
                showContextMenuAutomatically: false,
                onTextSelectionChange: _onSelection,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showHighlights() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (context) {
        if (_highlights.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No highlights yet. Select text in the book.'),
          );
        }
        return ListView.builder(
          itemCount: _highlights.length,
          itemBuilder: (context, index) {
            final item = _highlights[index];
            return ListTile(
              title: Text(item.selectedText, maxLines: 3, overflow: TextOverflow.ellipsis),
              subtitle: Text('Page ${item.page}'),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await ref.read(libraryRepositoryProvider).deleteHighlight(item.id);
                  setState(() => _highlights = _highlights.where((h) => h.id != item.id).toList());
                  if (context.mounted) Navigator.pop(context);
                },
              ),
              onTap: () {
                Navigator.pop(context);
                _controller.goToPage(pageNumber: item.page);
              },
            );
          },
        );
      },
    );
  }
}
