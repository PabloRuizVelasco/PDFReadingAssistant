import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:pdfrx/pdfrx.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../app_constants.dart';
import '../models/models.dart';
import 'library_repository.dart';
import '../util/chunk_text.dart';

class PdfIngestService {
  PdfIngestService(this._client, this._repo);

  final SupabaseClient _client;
  final LibraryRepository _repo;

  Future<void> ingestFile({
    required LibraryDocument document,
    required String localPath,
  }) async {
    await _repo.updateIngestStatus(documentId: document.id, status: 'processing');
    PdfDocument? pdf;
    try {
      pdf = await PdfDocument.openFile(localPath);
      final chunks = <Map<String, dynamic>>[];
      for (var i = 0; i < pdf.pages.length; i++) {
        final pageText = await pdf.pages[i].loadStructuredText();
        final text = pageText.fullText.trim();
        if (text.isEmpty) continue;
        for (final piece in chunkText(text, size: kChunkChars, overlap: kChunkOverlap)) {
          chunks.add({'page': i + 1, 'content': piece});
        }
      }
      if (chunks.isEmpty) {
        await _repo.updateIngestStatus(documentId: document.id, status: 'no_text');
        return;
      }

      const batchSize = 40;
      for (var i = 0; i < chunks.length; i += batchSize) {
        final end = (i + batchSize > chunks.length) ? chunks.length : i + batchSize;
        final response = await _client.functions.invoke(
          'ingest',
          body: {
            'document_id': document.id,
            'replace': i == 0,
            'chunks': chunks.sublist(i, end),
          },
        );
        if (response.status >= 400) {
          throw Exception('Ingest failed: ${response.data}');
        }
      }
      await _repo.updateIngestStatus(documentId: document.id, status: 'ready');
    } catch (error) {
      await _repo.updateIngestStatus(
        documentId: document.id,
        status: 'failed',
        error: error.toString(),
      );
      rethrow;
    } finally {
      pdf?.dispose();
    }
  }
}

class AskRequest {
  const AskRequest({
    required this.documentId,
    required this.mode,
    required this.highlightText,
    required this.page,
    required this.conversationId,
    this.highlightId,
    this.question,
  });

  final String documentId;
  final String conversationId;
  final String mode;
  final String highlightText;
  final int page;
  final String? highlightId;
  final String? question;
}

class AiAssistantService {
  AiAssistantService(this._client, this._supabaseUrl, this._anonKey);

  final SupabaseClient _client;
  final String _supabaseUrl;
  final String _anonKey;

  Stream<String> ask(AskRequest request) async* {
    final session = _client.auth.currentSession;
    if (session == null) {
      throw StateError('Not signed in');
    }
    final uri = Uri.parse('$_supabaseUrl/functions/v1/ask');
    final httpRequest = http.Request('POST', uri)
      ..headers.addAll({
        'Authorization': 'Bearer ${session.accessToken}',
        'apikey': _anonKey,
        'Content-Type': 'application/json',
      })
      ..body = jsonEncode({
        'document_id': request.documentId,
        'conversation_id': request.conversationId,
        'highlight_id': request.highlightId,
        'highlight_text': request.highlightText,
        'page': request.page,
        'mode': request.mode,
        'question': request.question,
      });

    final client = http.Client();
    try {
      final response = await client.send(httpRequest);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final body = await response.stream.bytesToString();
        throw Exception('Assistant error (${response.statusCode}): $body');
      }

      final buffer = StringBuffer();
      await for (final chunk in response.stream.transform(utf8.decoder)) {
        buffer.write(chunk);
        final parts = buffer.toString().split('\n');
        buffer
          ..clear()
          ..write(parts.removeLast());
        for (final line in parts) {
          final trimmed = line.trim();
          if (trimmed.isEmpty || !trimmed.startsWith('data:')) continue;
          final data = trimmed.substring(5).trim();
          if (data == '[DONE]') return;
          try {
            final json = jsonDecode(data) as Map<String, dynamic>;
            final token = json['token'] as String?;
            if (token != null && token.isNotEmpty) {
              yield token;
            }
            final error = json['error'] as String?;
            if (error != null) {
              throw Exception(error);
            }
          } catch (error) {
            if (error is Exception) rethrow;
          }
        }
      }
    } finally {
      client.close();
    }
  }
}
