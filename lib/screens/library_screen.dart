import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../models/models.dart';
import '../providers.dart';
import 'reader_screen.dart';

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docs = ref.watch(documentsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Library'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: () => ref.read(supabaseClientProvider).auth.signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _importPdf(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Add PDF'),
      ),
      body: docs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('$error')),
        data: (items) {
          if (items.isEmpty) {
            return const Center(
              child: Text('Add a PDF to start reading like a book.'),
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.all(16),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 260,
              childAspectRatio: 0.72,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) => _DocumentCard(document: items[index]),
          );
        },
      ),
    );
  }

  Future<void> _importPdf(BuildContext context, WidgetRef ref) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (file == null) return;
    final Uint8List bytes = await file.readAsBytes();

    if (context.mounted) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => const AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 16),
              Expanded(child: Text('Uploading and indexing…')),
            ],
          ),
        ),
      );
    }

    try {
      await pdfrxFlutterInitialize();
      final pdf = await PdfDocument.openData(bytes);
      final pageCount = pdf.pages.length;
      pdf.dispose();
      final title = p.basenameWithoutExtension(file.name);
      final repo = ref.read(libraryRepositoryProvider);
      final document = await repo.createDocument(
        title: title,
        bytes: bytes,
        pageCount: pageCount,
      );
      final local = await repo.ensureLocalPdf(document);
      await ref.read(ingestServiceProvider).ingestFile(
            document: document,
            localPath: local.path,
          );
      ref.invalidate(documentsProvider);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }
}

class _DocumentCard extends ConsumerWidget {
  const _DocumentCard({required this.document});

  final LibraryDocument document;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => ReaderScreen(document: document)),
          );
        },
        onLongPress: () async {
          final ok = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Remove from library?'),
              content: Text(document.title),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
              ],
            ),
          );
          if (ok == true) {
            await ref.read(libraryRepositoryProvider).deleteDocument(document);
            ref.invalidate(documentsProvider);
          }
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.menu_book_rounded, size: 48, color: scheme.primary),
              const Spacer(),
              Text(
                document.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text('${document.pageCount} pages'),
              const SizedBox(height: 4),
              Text(
                _statusLabel(document.ingestStatus),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'ready':
        return 'Ready for AI';
      case 'processing':
        return 'Indexing…';
      case 'no_text':
        return 'No selectable text';
      case 'failed':
        return 'Index failed';
      default:
        return 'Waiting to index';
    }
  }
}
