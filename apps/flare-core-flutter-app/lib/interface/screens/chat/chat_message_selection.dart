part of 'chat_screen.dart';

mixin _ChatMessageSelection on ConsumerState<ChatScreen> {
  String get _cid;
  FlareChatCopy get _c;

  bool _multiSelectMode = false;
  final Set<String> _multiSelectKeys = <String>{};

  void _exitMultiSelect() {
    setState(() {
      _multiSelectMode = false;
      _multiSelectKeys.clear();
    });
  }

  void _toggleMultiSelectKey(String messageKey) {
    setState(() {
      if (_multiSelectKeys.contains(messageKey)) {
        _multiSelectKeys.remove(messageKey);
      } else {
        _multiSelectKeys.add(messageKey);
      }
    });
  }

  void _startMultiSelectWith(String messageKey) {
    setState(() {
      _multiSelectMode = true;
      _multiSelectKeys
        ..clear()
        ..add(messageKey);
    });
  }

  List<Message> _selectedMessages() {
    if (_multiSelectKeys.isEmpty) return const [];
    final list = ref.read(messageProvider(_cid));
    final out = <Message>[];
    for (final key in _multiSelectKeys) {
      final m = messageRowViewModelForKey(list, key)?.message;
      if (m != null) out.add(m);
    }
    return out;
  }

  String _messageOperationId(Message message) {
    final sid = message.serverId.trim();
    if (sid.isNotEmpty) return sid;
    return message.clientMsgId.trim();
  }

  Future<void> _forwardSelected({required bool merge}) async {
    final selected = _selectedMessages();
    final ids = selected
        .map(_messageOperationId)
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
    if (ids.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_c.nothingToForward)));
      return;
    }
    try {
      await ref
          .read(imOutboundProvider)
          .chatForwardMessages(
            _cid,
            messageIds: ids,
            merge: merge,
            title: merge
                ? _c.forwardMergedCount(ids.length)
                : _c.forwardMessage,
          );
      _exitMultiSelect();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_c.forwardedToCurrent)));
    } catch (e, st) {
      debugPrint('forward selected failed: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_c.forwardFailed(e))));
    }
  }

  Future<void> _deleteSelectedForSelf() async {
    final ids = _selectedMessages()
        .map(_messageOperationId)
        .where((id) => id.isNotEmpty)
        .toList(growable: false);
    if (ids.isEmpty) return;
    try {
      for (final id in ids) {
        await ref.read(imOutboundProvider).chatDeleteForSelf(_cid, id);
      }
      _exitMultiSelect();
    } catch (e, st) {
      debugPrint('delete selected failed: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_c.deleteFailed(e))));
    }
  }
}
