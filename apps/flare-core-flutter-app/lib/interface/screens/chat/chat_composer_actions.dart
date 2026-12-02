part of 'chat_screen.dart';

mixin _ChatComposerActions on ConsumerState<ChatScreen> {
  String get _cid;
  FlareChatCopy get _c;

  String? get _replyTargetMessageKey;
  void _clearReplyTarget();
  void _dismissComposerMoreGrid();

  Future<void> _handleOutboundSendText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final key = _replyTargetMessageKey;
    if (key != null && key.isNotEmpty) {
      final list = ref.read(messageProvider(_cid));
      final vm = messageRowViewModelForKey(list, key);
      final quoted = vm?.message;
      if (quoted == null || quoted.isRecalled) {
        _clearReplyTarget();
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(_c.quoteFallbackPlain)));
        }
        await ref
            .read(imOutboundProvider)
            .chatSendTextAndClearDraft(_cid, trimmed);
        return;
      }
      try {
        await ref
            .read(imOutboundProvider)
            .chatSendQuoteTextAndClearDraft(_cid, trimmed, quoted);
        _clearReplyTarget();
      } catch (e, st) {
        debugPrint('send quote failed: $e\n$st');
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_c.quoteSendFailed(e))));
      }
      return;
    }
    await ref.read(imOutboundProvider).chatSendTextAndClearDraft(_cid, trimmed);
  }

  Future<void> _handleOutboundEmoji(String packKey) async {
    final key = packKey.trim();
    if (key.isEmpty) return;
    if (_replyTargetMessageKey != null) {
      _clearReplyTarget();
    }
    await ref.read(messageProvider(_cid).notifier).sendEmoji(key);
  }

  Future<void> _handleOutboundSticker(ComposerStickerPick pick) async {
    if (_replyTargetMessageKey != null) {
      _clearReplyTarget();
    }
    await ref
        .read(messageProvider(_cid).notifier)
        .sendSticker(
          stickerId: pick.stickerId,
          packageId: pick.packageId,
          url: pick.assetPath,
          width: 120,
          height: 120,
          stickerFormat: 'webp',
        );
  }

  Future<void> _handleOutboundRichDoc(
    ChatRichDocInputFormat format,
    String source,
  ) async {
    if (_replyTargetMessageKey != null) {
      _clearReplyTarget();
    }
    try {
      await ref
          .read(imOutboundProvider)
          .chatSendRichDoc(
            _cid,
            format: _richDocWireFormat(format),
            source: source,
          );
    } catch (e, st) {
      debugPrint('send rich doc failed: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_c.richTextSendFailed(e))));
    }
  }

  Future<void> _handleOutboundBusinessMessage(
    ChatBusinessMessageKind kind,
  ) async {
    if (_replyTargetMessageKey != null) {
      _clearReplyTarget();
    }
    try {
      switch (kind) {
        case ChatBusinessMessageKind.location:
          await _showSendLocationDialog();
        case ChatBusinessMessageKind.contactCard:
          await _showSendContactCardDialog();
      }
    } catch (e, st) {
      debugPrint('send business message failed: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_c.sendFailed(e))));
    }
  }

  Map<String, String>? _parseStringMapLines(String raw) {
    final out = <String, String>{};
    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final t = line.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      final eq = t.indexOf('=');
      final col = t.indexOf(':');
      var sep = -1;
      if (eq >= 0 && (col < 0 || eq <= col)) {
        sep = eq;
      } else if (col >= 0) {
        sep = col;
      }
      if (sep < 0) continue;
      final key = t.substring(0, sep).trim();
      final value = t.substring(sep + 1).trim();
      if (key.isNotEmpty) out[key] = value;
    }
    return out.isEmpty ? null : out;
  }

  List<Map<String, dynamic>> _parseImageGroupLines(String raw) {
    final out = <Map<String, dynamic>>[];
    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final t = line.trim();
      if (t.isEmpty || t.startsWith('#')) continue;
      final pipe = t.indexOf('|');
      final imageId = pipe >= 0 ? t.substring(0, pipe).trim() : '';
      final url = pipe >= 0 ? t.substring(pipe + 1).trim() : t;
      out.add({
        'uuid': '',
        'imageId': imageId.isNotEmpty || !url.startsWith('http')
            ? (imageId.isNotEmpty ? imageId : url)
            : '',
        'url': url.startsWith('http') ? url : '',
        'mimeType': '',
        'size': 0,
        'width': 0,
        'height': 0,
        'format': 0,
        'animated': false,
      });
    }
    return out;
  }

  String? _nonEmpty(String? value) {
    final t = (value ?? '').trim();
    return t.isEmpty ? null : t;
  }

  int? _intOrNull(String? value) {
    final t = (value ?? '').trim();
    if (t.isEmpty) return null;
    return int.tryParse(t);
  }

  double _requiredDouble(Map<String, String> values, String key, String label) {
    final v = double.tryParse((values[key] ?? '').trim());
    if (v == null) throw StateError(_c.mustBeNumber(label));
    return v;
  }

  ({String op, Map<String, dynamic> params}) _buildSdkMessageParams(
    SdkMessageBuildKind kind,
    Map<String, String> values,
  ) {
    switch (kind) {
      case SdkMessageBuildKind.threadReply:
        return (
          op: 'create_thread_reply',
          params: {
            'threadId': (values['threadId'] ?? '').trim(),
            'text': values['text'] ?? '',
          },
        );
      case SdkMessageBuildKind.imageGroup:
        final images = _parseImageGroupLines(values['imageLines'] ?? '');
        if (images.isEmpty) throw StateError(_c.atLeastOneImageRow);
        return (
          op: 'create_with_content',
          params: {
            'content': {
              'contentType': 'image_group',
              'images': images,
              'description': (values['description'] ?? '').trim(),
              'metadata':
                  _parseStringMapLines(values['metadata'] ?? '') ??
                  <String, String>{},
            },
          },
        );
      case SdkMessageBuildKind.location:
        return (
          op: 'create_location',
          params: {
            'longitude': _requiredDouble(values, 'longitude', _c.longitude),
            'latitude': _requiredDouble(values, 'latitude', _c.latitude),
            if (_nonEmpty(values['title']) != null)
              'title': _nonEmpty(values['title']),
            if (_nonEmpty(values['address']) != null)
              'address': _nonEmpty(values['address']),
            if (_intOrNull(values['zoom']) != null)
              'zoom': _intOrNull(values['zoom']),
            if (_nonEmpty(values['snapshotUrl']) != null)
              'snapshotUrl': _nonEmpty(values['snapshotUrl']),
            if (_nonEmpty(values['snapshotLocalPath']) != null)
              'snapshotLocalPath': _nonEmpty(values['snapshotLocalPath']),
          },
        );
      case SdkMessageBuildKind.card:
        return (op: 'create_card', params: _compact(values));
      case SdkMessageBuildKind.sticker:
        return (
          op: 'create_sticker',
          params: {
            'stickerId': (values['stickerId'] ?? '').trim(),
            if (_nonEmpty(values['packageId']) != null)
              'packageId': _nonEmpty(values['packageId']),
            if (_nonEmpty(values['url']) != null)
              'url': _nonEmpty(values['url']),
            if (_intOrNull(values['width']) != null)
              'width': _intOrNull(values['width']),
            if (_intOrNull(values['height']) != null)
              'height': _intOrNull(values['height']),
            if (_nonEmpty(values['format']) != null)
              'format': _nonEmpty(values['format']),
          },
        );
      case SdkMessageBuildKind.linkCard:
        return (op: 'create_link_card', params: _compact(values));
      case SdkMessageBuildKind.notification:
        return (op: 'create_notification', params: _compact(values));
      case SdkMessageBuildKind.custom:
        return (
          op: 'create_custom',
          params: {'type': (values['type'] ?? '').trim()},
        );
      case SdkMessageBuildKind.placeholder:
        return (
          op: 'create_placeholder',
          params: {'reason': (values['reason'] ?? '').trim()},
        );
    }
  }

  Map<String, dynamic> _compact(Map<String, String> values) {
    final out = <String, dynamic>{};
    for (final e in values.entries) {
      final v = e.value.trim();
      if (v.isNotEmpty) out[e.key] = v;
    }
    return out;
  }

  Widget _businessTextField(
    TextEditingController controller, {
    required String label,
    String? hint,
    IconData? icon,
    TextInputType? keyboardType,
    ValueChanged<String>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        onChanged: onChanged,
        style: TextStyle(
          fontSize: kit_sizes.FlareSizes.fontSizeXl,
          height: 1.25,
          fontWeight: FontWeight.w500,
          color: kit_theme.FlareColors.of(context).textPrimary,
        ),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          prefixIcon: icon == null
              ? null
              : Icon(
                  icon,
                  size: 19,
                  color: kit_theme.FlareColors.of(context).textSecondary,
                ),
          filled: true,
          fillColor: kit_theme.FlareColors.of(context).bgSecondary,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          labelStyle: TextStyle(
            fontSize: kit_sizes.FlareSizes.fontSizeSm,
            fontWeight: FontWeight.w600,
            color: kit_theme.FlareColors.of(context).textSecondary,
          ),
          hintStyle: TextStyle(
            fontSize: kit_sizes.FlareSizes.fontSizeLg,
            color: kit_theme.FlareColors.of(
              context,
            ).textSecondary.withValues(alpha: 0.78),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 13,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: kit_theme.FlareColors.of(context).borderSecondary,
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: kit_theme.FlareColors.of(context).borderSecondary,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: kit_theme.FlareColors.of(context).primary,
              width: 1.4,
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> _showBusinessMessageDialog({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accent,
    required List<Widget> fields,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.38),
      builder: (ctx) {
        return AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.only(
            left: 22,
            right: 22,
            bottom: MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Material(
                color: Colors.transparent,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: kit_theme.FlareColors.of(context).bgPrimary,
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 28,
                        offset: const Offset(0, 16),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Icon(icon, color: accent, size: 25),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize:
                                            kit_sizes.FlareSizes.fontSize4xl,
                                        height: 1.2,
                                        fontWeight: FontWeight.w800,
                                        color: kit_theme.FlareColors.of(
                                          context,
                                        ).textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      subtitle,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize:
                                            kit_sizes.FlareSizes.fontSizeSm,
                                        height: 1.25,
                                        color: kit_theme.FlareColors.of(
                                          context,
                                        ).textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          ...fields,
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextButton(
                                  style: TextButton.styleFrom(
                                    foregroundColor: kit_theme.FlareColors.of(
                                      context,
                                    ).primary,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 13,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: Text(
                                    _c.cancel,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: kit_theme.FlareColors.of(
                                      context,
                                    ).primary,
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 13,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: Text(
                                    _c.send,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    return ok == true;
  }

  Future<void> _showSendLocationDialog() async {
    final picked = await showLocationPickerSheet(context);
    if (picked == null || !mounted) return;
    await ref
        .read(imOutboundProvider)
        .chatSendLocation(
          _cid,
          latitude: picked.latitude,
          longitude: picked.longitude,
          title: picked.title,
          address: picked.address,
          zoom: picked.zoom,
          snapshotUrl: picked.snapshotUrl,
        );
  }

  Future<void> _showSendContactCardDialog() async {
    final me = ref.read(currentUserProvider);
    final id = TextEditingController(text: me?.userId ?? '');
    final name = TextEditingController(
      text: me?.displayName ?? me?.userId ?? '',
    );
    final subtitle = TextEditingController(text: _c.defaultUserName);
    final avatar = TextEditingController(text: me?.avatar ?? '');
    try {
      final ok = await _showBusinessMessageDialog(
        title: _c.sendCard,
        subtitle: _c.sendCardDesc,
        icon: Icons.badge_rounded,
        accent: kit_theme.FlareColors.of(context).primaryActive,
        fields: [
          _businessTextField(
            id,
            label: _c.userId,
            icon: Icons.alternate_email_rounded,
          ),
          _businessTextField(
            name,
            label: _c.displayName,
            icon: Icons.person_outline_rounded,
          ),
          _businessTextField(
            subtitle,
            label: _c.subtitleLabel,
            icon: Icons.short_text_rounded,
          ),
          _businessTextField(
            avatar,
            label: _c.avatarUrlOptional,
            hint: 'https://...',
            icon: Icons.image_outlined,
          ),
        ],
      );
      if (!ok) return;
      await ref
          .read(imOutboundProvider)
          .chatSendContactCard(
            _cid,
            id: id.text,
            cardType: 'user',
            title: name.text,
            subtitle: subtitle.text,
            avatar: avatar.text,
          );
    } finally {
      id.dispose();
      name.dispose();
      subtitle.dispose();
      avatar.dispose();
    }
  }

  Future<void> _showSdkMessageBuildMenu() async {
    _dismissComposerMoreGrid();
    final draft = await showSdkMessageBuildSheet(context);
    if (draft == null || !mounted) return;
    try {
      final request = _buildSdkMessageParams(draft.kind, draft.values);
      await ref
          .read(imOutboundProvider)
          .chatSendMessageBuild(_cid, request.op, request.params);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_c.sdkMessageSent)));
    } catch (e, st) {
      debugPrint('send sdk message build failed: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_c.sendFailed(e))));
    }
  }
}

String _richDocWireFormat(ChatRichDocInputFormat format) {
  return switch (format) {
    ChatRichDocInputFormat.markdown => 'markdown',
    ChatRichDocInputFormat.html => 'html',
    ChatRichDocInputFormat.docJson => 'docJson',
  };
}
