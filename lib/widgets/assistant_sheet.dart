import 'package:flutter/material.dart';

import '../models/models.dart';

class AssistantSheet extends StatefulWidget {
  const AssistantSheet({
    super.key,
    required this.title,
    required this.selection,
    required this.history,
    required this.initialStream,
    required this.onAsk,
  });

  final String title;
  final String selection;
  final List<ChatMessage> history;
  final Stream<String>? initialStream;
  final Stream<String> Function(String question) onAsk;

  @override
  State<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends State<AssistantSheet> {
  final _question = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <_Bubble>[];
  bool _streaming = false;

  @override
  void initState() {
    super.initState();
    for (final message in widget.history) {
      _messages.add(_Bubble(role: message.role, text: message.content));
    }
    if (widget.initialStream != null) {
      _listen(widget.initialStream!);
    }
  }

  @override
  void dispose() {
    _question.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _listen(Stream<String> stream) async {
    setState(() => _streaming = true);
    final buffer = StringBuffer();
    _messages.add(const _Bubble(role: 'assistant', text: ''));
    try {
      await for (final token in stream) {
        buffer.write(token);
        setState(() {
          _messages[_messages.length - 1] = _Bubble(role: 'assistant', text: buffer.toString());
        });
        _jump();
      }
    } catch (error) {
      setState(() {
        _messages[_messages.length - 1] = _Bubble(
          role: 'assistant',
          text: buffer.isEmpty ? 'Could not get an answer: $error' : '${buffer.toString()}\n\n($error)',
        );
      });
    } finally {
      if (mounted) setState(() => _streaming = false);
    }
  }

  void _jump() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  Future<void> _send() async {
    final text = _question.text.trim();
    if (text.isEmpty || _streaming) return;
    _question.clear();
    setState(() => _messages.add(_Bubble(role: 'user', text: text)));
    _jump();
    await _listen(widget.onAsk(text));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 12,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              widget.selection,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Divider(),
            Expanded(
              child: ListView.builder(
                controller: _scroll,
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  final bubble = _messages[index];
                  final isUser = bubble.role == 'user';
                  return Align(
                    alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      padding: const EdgeInsets.all(12),
                      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
                      decoration: BoxDecoration(
                        color: isUser
                            ? Theme.of(context).colorScheme.primaryContainer
                            : Theme.of(context).colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: SelectableText(bubble.text.isEmpty ? '…' : bubble.text),
                    ),
                  );
                },
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _question,
                    enabled: !_streaming,
                    decoration: const InputDecoration(
                      hintText: 'Ask about this highlight or the book…',
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                IconButton(
                  onPressed: _streaming ? null : _send,
                  icon: const Icon(Icons.send),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Bubble {
  const _Bubble({required this.role, required this.text});
  final String role;
  final String text;
}
