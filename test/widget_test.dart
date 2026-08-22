import 'package:ai_pdf_reader/util/chunk_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('chunkText splits long strings with overlap', () {
    final text = List.filled(50, 'word').join(' ');
    final chunks = chunkText(text, size: 40, overlap: 8);
    expect(chunks, isNotEmpty);
    expect(chunks.first.length, lessThanOrEqualTo(40));
    expect(chunkText('   '), isEmpty);
    expect(chunkText('short'), ['short']);
  });
}
