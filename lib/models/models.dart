class LibraryDocument {
  const LibraryDocument({
    required this.id,
    required this.userId,
    required this.title,
    required this.storagePath,
    required this.pageCount,
    required this.ingestStatus,
    required this.createdAt,
    this.ingestError,
  });

  final String id;
  final String userId;
  final String title;
  final String storagePath;
  final int pageCount;
  final String ingestStatus;
  final String? ingestError;
  final DateTime createdAt;

  bool get isReady => ingestStatus == 'ready';
  bool get hasNoText => ingestStatus == 'no_text';

  factory LibraryDocument.fromMap(Map<String, dynamic> map) {
    return LibraryDocument(
      id: map['id'] as String,
      userId: map['user_id'] as String,
      title: map['title'] as String,
      storagePath: map['storage_path'] as String,
      pageCount: (map['page_count'] as num?)?.toInt() ?? 0,
      ingestStatus: map['ingest_status'] as String? ?? 'pending',
      ingestError: map['ingest_error'] as String?,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

class HighlightRect {
  const HighlightRect({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  Map<String, dynamic> toJson() => {
        'left': left,
        'top': top,
        'right': right,
        'bottom': bottom,
      };

  factory HighlightRect.fromJson(Map<String, dynamic> json) {
    return HighlightRect(
      left: (json['left'] as num).toDouble(),
      top: (json['top'] as num).toDouble(),
      right: (json['right'] as num).toDouble(),
      bottom: (json['bottom'] as num).toDouble(),
    );
  }
}

class HighlightItem {
  const HighlightItem({
    required this.id,
    required this.documentId,
    required this.page,
    required this.selectedText,
    required this.rects,
    required this.color,
    required this.createdAt,
    this.startIndex,
    this.endIndex,
  });

  final String id;
  final String documentId;
  final int page;
  final String selectedText;
  final int? startIndex;
  final int? endIndex;
  final List<HighlightRect> rects;
  final String color;
  final DateTime createdAt;

  factory HighlightItem.fromMap(Map<String, dynamic> map) {
    final rawRects = map['rects'];
    final rects = <HighlightRect>[];
    if (rawRects is List) {
      for (final item in rawRects) {
        if (item is Map<String, dynamic>) {
          rects.add(HighlightRect.fromJson(item));
        } else if (item is Map) {
          rects.add(HighlightRect.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return HighlightItem(
      id: map['id'] as String,
      documentId: map['document_id'] as String,
      page: (map['page'] as num).toInt(),
      selectedText: map['selected_text'] as String,
      startIndex: (map['start_index'] as num?)?.toInt(),
      endIndex: (map['end_index'] as num?)?.toInt(),
      rects: rects,
      color: map['color'] as String? ?? '#FDE047',
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
  });

  final String id;
  final String role;
  final String content;
  final DateTime createdAt;

  factory ChatMessage.fromMap(Map<String, dynamic> map) {
    return ChatMessage(
      id: map['id'] as String,
      role: map['role'] as String,
      content: map['content'] as String,
      createdAt: DateTime.parse(map['created_at'] as String),
    );
  }
}
