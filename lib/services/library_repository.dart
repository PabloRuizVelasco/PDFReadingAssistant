import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../app_constants.dart';
import '../models/models.dart';

class LibraryRepository {
  LibraryRepository(this._client);

  final SupabaseClient _client;
  static const _uuid = Uuid();

  User get _user {
    final user = _client.auth.currentUser;
    if (user == null) {
      throw StateError('Not signed in');
    }
    return user;
  }

  Future<List<LibraryDocument>> listDocuments() async {
    final rows = await _client
        .from('documents')
        .select()
        .eq('user_id', _user.id)
        .order('created_at', ascending: false);
    return (rows as List)
        .map((row) => LibraryDocument.fromMap(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  Future<LibraryDocument> createDocument({
    required String title,
    required Uint8List bytes,
    required int pageCount,
  }) async {
    if (bytes.length > kMaxPdfBytes) {
      throw Exception('PDF is larger than 50 MB.');
    }
    if (pageCount > kMaxPdfPages) {
      throw Exception('PDF has more than $kMaxPdfPages pages.');
    }

    final id = _uuid.v4();
    final storagePath = '${_user.id}/$id.pdf';
    await _client.storage.from(kStorageBucket).uploadBinary(
          storagePath,
          bytes,
          fileOptions: const FileOptions(
            contentType: 'application/pdf',
            upsert: false,
          ),
        );

    final row = await _client
        .from('documents')
        .insert({
          'id': id,
          'user_id': _user.id,
          'title': title,
          'storage_path': storagePath,
          'page_count': pageCount,
          'ingest_status': 'pending',
        })
        .select()
        .single();

    return LibraryDocument.fromMap(Map<String, dynamic>.from(row));
  }

  Future<void> updateIngestStatus({
    required String documentId,
    required String status,
    String? error,
  }) async {
    await _client.from('documents').update({
      'ingest_status': status,
      'ingest_error': error,
    }).eq('id', documentId);
  }

  Future<void> deleteDocument(LibraryDocument document) async {
    await _client.from('documents').delete().eq('id', document.id);
    try {
      await _client.storage.from(kStorageBucket).remove([document.storagePath]);
    } catch (_) {}
    try {
      final cache = await cachedFileFor(document.id);
      if (await cache.exists()) {
        await cache.delete();
      }
    } catch (_) {}
  }

  Future<File> ensureLocalPdf(LibraryDocument document) async {
    final file = await cachedFileFor(document.id);
    if (await file.exists() && await file.length() > 0) {
      return file;
    }
    final bytes = await _client.storage.from(kStorageBucket).download(document.storagePath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<File> cachedFileFor(String documentId) async {
    final dir = await getApplicationSupportDirectory();
    return File(p.join(dir.path, 'pdf_cache', '$documentId.pdf'));
  }

  Future<List<HighlightItem>> listHighlights(String documentId) async {
    final rows = await _client
        .from('highlights')
        .select()
        .eq('document_id', documentId)
        .order('created_at', ascending: true);
    return (rows as List)
        .map((row) => HighlightItem.fromMap(Map<String, dynamic>.from(row as Map)))
        .toList();
  }

  Future<HighlightItem> insertHighlight({
    required String documentId,
    required int page,
    required String selectedText,
    int? startIndex,
    int? endIndex,
    required List<HighlightRect> rects,
  }) async {
    final row = await _client
        .from('highlights')
        .insert({
          'user_id': _user.id,
          'document_id': documentId,
          'page': page,
          'selected_text': selectedText,
          'start_index': startIndex,
          'end_index': endIndex,
          'rects': rects.map((r) => r.toJson()).toList(),
          'color': '#FDE047',
        })
        .select()
        .single();
    return HighlightItem.fromMap(Map<String, dynamic>.from(row));
  }

  Future<void> deleteHighlight(String id) async {
    await _client.from('highlights').delete().eq('id', id);
  }

  Future<String> getOrCreateConversation(String documentId) async {
    final existing = await _client
        .from('conversations')
        .select('id')
        .eq('document_id', documentId)
        .eq('user_id', _user.id)
        .order('created_at')
        .limit(1);
    if (existing.isNotEmpty) {
      return existing.first['id'] as String;
    }
    final row = await _client
        .from('conversations')
        .insert({
          'user_id': _user.id,
          'document_id': documentId,
        })
        .select('id')
        .single();
    return row['id'] as String;
  }

  Future<List<ChatMessage>> listMessages(String conversationId) async {
    final rows = await _client
        .from('messages')
        .select()
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: true);
    return (rows as List)
        .map((row) => ChatMessage.fromMap(Map<String, dynamic>.from(row as Map)))
        .toList();
  }
}
