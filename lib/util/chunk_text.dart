List<String> chunkText(
  String text, {
  int size = 2000,
  int overlap = 200,
}) {
  final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (cleaned.isEmpty) return const [];
  if (cleaned.length <= size) return [cleaned];

  final chunks = <String>[];
  var start = 0;
  while (start < cleaned.length) {
    final end = (start + size > cleaned.length) ? cleaned.length : start + size;
    chunks.add(cleaned.substring(start, end).trim());
    if (end >= cleaned.length) break;
    start = end - overlap;
    if (start < 0) start = 0;
  }
  return chunks.where((c) => c.isNotEmpty).toList();
}
