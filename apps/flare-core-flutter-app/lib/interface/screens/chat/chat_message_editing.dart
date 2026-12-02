part of 'chat_screen.dart';

mixin _ChatMessageEditing on ConsumerState<ChatScreen> {
  String get _cid;
  FlareChatCopy get _c;

  Future<void> _editOwnMessage(Message message) async {
    final content = message.content;
    if (content is TextContent) {
      await _editOwnTextMessage(message, content.text);
      return;
    }
    if (content is RichDocContent) {
      await _editOwnRichDocMessage(message, content);
    }
  }

  Future<void> _editOwnTextMessage(Message message, String text) async {
    final controller = TextEditingController(text: text);
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return AlertDialog(
              title: Text(_c.editMessage),
              content: ExtendedTextField(
                controller: controller,
                maxLines: 4,
                specialTextSpanBuilder:
                    PlainTextMarkdownDetect.isMarkdown(controller.text)
                    ? null
                    : ComposerEmojiSpanBuilder(
                        inlineSize: 15 * 1.72,
                        localeTag: Localizations.maybeLocaleOf(
                          dialogCtx,
                        )?.toLanguageTag(),
                      ),
                onChanged: (_) => setDialogState(() {}),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(_c.cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(_c.save),
                ),
              ],
            );
          },
        ),
      );
      if (ok != true || !mounted) return;
      final next = controller.text.trim();
      if (next.isEmpty || next == text) return;
      await ref
          .read(imOutboundProvider)
          .chatEditOwnText(_cid, message.serverId, next);
    } finally {
      controller.dispose();
    }
  }

  Future<void> _editOwnRichDocMessage(
    Message message,
    RichDocContent content,
  ) async {
    final initialDocJson = content.docJson.trim();
    final initialPlain = content.plainText.trim();
    final initialFormat = initialDocJson.isNotEmpty
        ? ChatRichDocInputFormat.docJson
        : ChatRichDocInputFormat.markdown;
    final controller = TextEditingController(
      text: initialDocJson.isNotEmpty ? initialDocJson : initialPlain,
    );
    var selected = initialFormat;
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            final label = switch (selected) {
              ChatRichDocInputFormat.markdown => 'Markdown',
              ChatRichDocInputFormat.html => 'HTML',
              ChatRichDocInputFormat.docJson => 'Doc JSON',
            };
            return AlertDialog(
              title: Text(_c.editRichText),
              content: SizedBox(
                width: 560,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SegmentedButton<ChatRichDocInputFormat>(
                        segments: const [
                          ButtonSegment(
                            value: ChatRichDocInputFormat.markdown,
                            label: Text('Markdown'),
                          ),
                          ButtonSegment(
                            value: ChatRichDocInputFormat.html,
                            label: Text('HTML'),
                          ),
                          ButtonSegment(
                            value: ChatRichDocInputFormat.docJson,
                            label: Text('JSON'),
                          ),
                        ],
                        selected: {selected},
                        showSelectedIcon: false,
                        onSelectionChanged: (next) {
                          setDialogState(() => selected = next.first);
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: controller,
                      maxLines: 10,
                      minLines: 6,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      decoration: InputDecoration(
                        labelText: label,
                        filled: true,
                        fillColor: kit_theme.FlareColors.of(
                          context,
                        ).bgSecondary,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(_c.cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(_c.save),
                ),
              ],
            );
          },
        ),
      );
      if (ok != true || !mounted) return;
      final next = controller.text.trim();
      if (next.isEmpty) return;
      if (selected == initialFormat &&
          next == (initialDocJson.isNotEmpty ? initialDocJson : initialPlain)) {
        return;
      }
      await ref
          .read(imOutboundProvider)
          .chatEditOwnRichDoc(
            _cid,
            message.serverId,
            format: _richDocWireFormat(selected),
            source: next,
          );
    } catch (e, st) {
      debugPrint('edit rich doc failed: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_c.richTextEditFailed(e))));
    } finally {
      controller.dispose();
    }
  }
}
