part of 'message_state_provider.dart';

String _safeJsonForLog(Object? value) {
  try {
    return jsonEncode(value);
  } catch (_) {
    return value.toString();
  }
}

mixin _MessageSending on StateNotifier<List<Message>> {
  Ref get _ref;
  MessageService get _messageService;
  String get conversationId;
  List<Message> _reapplyPeerReadToMessages(List<Message> list);

  static const Duration _sendUiTimeout = Duration(seconds: 30);
  static const Duration _ackSmoothStep = Duration(milliseconds: 45);
  static const int _ackSmoothMaxSlots = 8;
  static const List<Duration> _transientSendRetryDelays = [
    Duration(milliseconds: 300),
    Duration(milliseconds: 700),
    Duration(milliseconds: 1200),
    Duration(milliseconds: 2400),
    Duration(milliseconds: 4000),
  ];

  final Map<String, Timer> _sendTimeouts = {};
  final Map<String, Timer> _ackSmoothTimers = {};
  Timer? _ackSmoothResetTimer;
  int _ackSmoothSlot = 0;
  int _localPendingCounter = 0;

  @override
  void dispose() {
    for (final timer in _sendTimeouts.values) {
      timer.cancel();
    }
    for (final timer in _ackSmoothTimers.values) {
      timer.cancel();
    }
    _ackSmoothResetTimer?.cancel();
    super.dispose();
  }

  Future<void> sendQuoteText(String text, Message quoted) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final buildConversationId = await _conversationIdForMessageBuild();
    final created = await _messageService.createQuoteForSend(
      buildConversationId,
      trimmed,
      quoted,
    );
    await _sendCreated(created: created);
  }

  Future<void> sendText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final pending = _createLocalTextPending(trimmed);
    state = _reapplyPeerReadToMessages(_withPendingMessage(state, pending));
    _watchSendTimeout(pending.clientMsgId);

    late final CreatedSdkMessage created;
    try {
      final buildConversationId = await _conversationIdForMessageBuild();
      created = await _messageService.createTextForSend(
        buildConversationId,
        trimmed,
      );
    } catch (error, stackTrace) {
      _logBuildException('sendText.build', error, stackTrace);
      _applySendFailure(pending.clientMsgId, {'reason': error.toString()});
      return;
    }

    final pendingStillSending = state.any(
      (m) =>
          m.clientMsgId == pending.clientMsgId &&
          m.status == MessageStatus.sending,
    );
    if (!pendingStillSending) return;

    var optimistic = created.message;
    final me = _ref.read(currentUserProvider)?.userId ?? '';
    if (me.isNotEmpty && optimistic.senderId.isEmpty) {
      optimistic = optimistic.copyWith(senderId: me);
    }
    _replacePendingMessage(pending.clientMsgId, optimistic);
    _cancelSendTimeout(pending.clientMsgId);
    _watchSendTimeout(optimistic.clientMsgId);

    try {
      final ack = await _sendPreparedWithTransientRetry(
        sdkMessage: created.sdkMessage,
        clientMsgId: optimistic.clientMsgId,
      );
      // C 层 `flare_message_send` 与 dispatch `send` 一致：返回 SendAck 对象（曾错误地传裸 clientMsgId 导致 jsonDecode 失败 -> 误判失败）。
      if (_isQueuedSendAck(ack)) {
        return;
      }
      if (ack['success'] == false) {
        _applySendFailure(optimistic.clientMsgId, ack);
        return;
      }
      applySendAck(ack);
    } catch (error, stackTrace) {
      _logSendException('sendText', optimistic.clientMsgId, error, stackTrace);
      _applySendFailure(optimistic.clientMsgId, {'reason': error.toString()});
    }
  }

  Message _createLocalTextPending(String text) {
    final now = DateTime.now();
    final user = _ref.read(currentUserProvider);
    final senderId = user?.userId.trim() ?? '';
    final displayName = (user?.displayName.trim().isNotEmpty ?? false)
        ? user!.displayName.trim()
        : senderId;
    final clientMsgId =
        'local:${now.microsecondsSinceEpoch}:${_localPendingCounter++}';
    return Message(
      serverId: '',
      clientMsgId: clientMsgId,
      conversationId: conversationId,
      senderId: senderId,
      seq: 0,
      timestamp: now,
      clientTimestamp: now,
      content: TextContent(text),
      status: MessageStatus.sending,
      source: MessageSource.local,
      timelineKey: 'client:$clientMsgId',
      senderName: displayName,
      senderAvatar: user?.avatar ?? '',
      senderDisplayName: displayName,
    );
  }

  void _replacePendingMessage(String pendingClientMsgId, Message replacement) {
    final pendingId = pendingClientMsgId.trim();
    if (pendingId.isEmpty) {
      state = _reapplyPeerReadToMessages(
        _withPendingMessage(state, replacement),
      );
      return;
    }

    var replaced = false;
    final next = state.map((m) {
      if (m.clientMsgId != pendingId) return m;
      replaced = true;
      return replacement;
    }).toList();
    state = _reapplyPeerReadToMessages(
      replaced
          ? _timelineDisplayOrder(next)
          : _withPendingMessage(state, replacement),
    );
  }

  Future<String> _conversationIdForMessageBuild() async {
    final cid = conversationId.trim();
    if (cid.isEmpty) return cid;

    var conversation = conversationById(_ref.read(conversationProvider), cid);
    final selected = _ref.read(selectedConversationProvider);
    if (selected != null && selected.conversationId.trim() == cid) {
      conversation ??= selected;
    }

    if (conversation == null) {
      try {
        conversation = await _ref
            .read(conversationServiceProvider)
            .getConversation(cid);
        if (conversation != null) {
          _ref.read(conversationProvider.notifier).upsert(conversation);
        }
      } catch (error, stackTrace) {
        _logBuildException('conversation.get', error, stackTrace);
      }
    }

    if (conversation?.conversationType == ConversationType.single) {
      final peerUserId = (conversation?.peerUserId ?? '').trim();
      if (peerUserId.isNotEmpty) {
        final resolved = await _ref
            .read(conversationProvider.notifier)
            .openSingleChat(peerUserId);
        final resolvedId = resolved?.conversationId.trim() ?? '';
        if (resolvedId.isNotEmpty) return resolvedId;
      }
    }

    return cid;
  }

  Future<void> _sendCreated({required CreatedSdkMessage created}) async {
    var optimistic = created.message;
    final me = _ref.read(currentUserProvider)?.userId ?? '';
    if (me.isNotEmpty && optimistic.senderId.isEmpty) {
      optimistic = optimistic.copyWith(senderId: me);
    }
    state = _reapplyPeerReadToMessages(_withPendingMessage(state, optimistic));
    _watchSendTimeout(optimistic.clientMsgId);

    try {
      final ack = await _sendPreparedWithTransientRetry(
        sdkMessage: created.sdkMessage,
        clientMsgId: optimistic.clientMsgId,
      );
      if (_isQueuedSendAck(ack)) {
        return;
      }
      if (ack['success'] == false) {
        _applySendFailure(optimistic.clientMsgId, ack);
        return;
      }
      applySendAck(ack);
    } catch (error, stackTrace) {
      _logSendException(
        'sendPreparedMessage',
        optimistic.clientMsgId,
        error,
        stackTrace,
      );
      _applySendFailure(optimistic.clientMsgId, {'reason': error.toString()});
    }
  }

  Future<void> sendEmoji(String emoji) async {
    final e = emoji.trim();
    if (e.isEmpty) return;
    final buildConversationId = await _conversationIdForMessageBuild();
    final created = await _messageService.createEmojiForSend(
      buildConversationId,
      e,
    );
    await _sendCreated(created: created);
  }

  Future<void> sendSticker({
    required String stickerId,
    String? packageId,
    String? url,
    int? width,
    int? height,
    String? stickerFormat,
  }) async {
    final sid = stickerId.trim();
    if (sid.isEmpty) return;
    final buildConversationId = await _conversationIdForMessageBuild();
    final created = await _messageService.createStickerForSend(
      conversationId: buildConversationId,
      stickerId: sid,
      packageId: packageId,
      url: url,
      width: width,
      height: height,
      stickerFormat: stickerFormat,
    );
    await _sendCreated(created: created);
  }

  Future<void> sendImageByPath(String path) async {
    final p = path.trim();
    if (p.isEmpty) return;
    final buildConversationId = await _conversationIdForMessageBuild();
    final created = await _messageService.createImageForSend(
      buildConversationId,
      p,
    );
    await _sendCreated(created: created);
  }

  Future<void> sendVideoByPath(String path) async {
    final p = path.trim();
    if (p.isEmpty) return;
    final buildConversationId = await _conversationIdForMessageBuild();
    final created = await _messageService.createVideoForSend(
      buildConversationId,
      p,
    );
    await _sendCreated(created: created);
  }

  Future<void> sendAudioByPath(String path) async {
    final p = path.trim();
    if (p.isEmpty) return;
    final buildConversationId = await _conversationIdForMessageBuild();
    final created = await _messageService.createAudioForSend(
      buildConversationId,
      p,
    );
    await _sendCreated(created: created);
  }

  Future<void> sendFileByPath(String path) async {
    final p = path.trim();
    if (p.isEmpty) return;
    final buildConversationId = await _conversationIdForMessageBuild();
    final created = await _messageService.createFileForSend(
      buildConversationId,
      p,
    );
    await _sendCreated(created: created);
  }

  Future<void> sendRichDoc({
    required String format,
    required String source,
  }) async {
    final s = source.trim();
    if (s.isEmpty) return;
    final buildConversationId = await _conversationIdForMessageBuild();
    final created = await _messageService.createRichDocForSend(
      conversationId: buildConversationId,
      format: format,
      source: s,
    );
    await _sendCreated(created: created);
  }

  Future<void> sendLocation({
    required double latitude,
    required double longitude,
    String? title,
    String? address,
    int? zoom,
    String? snapshotUrl,
    String? snapshotLocalPath,
  }) async {
    final buildConversationId = await _conversationIdForMessageBuild();
    final created = await _messageService.createLocationForSend(
      conversationId: buildConversationId,
      latitude: latitude,
      longitude: longitude,
      title: title,
      address: address,
      zoom: zoom,
      snapshotUrl: snapshotUrl,
      snapshotLocalPath: snapshotLocalPath,
    );
    await _sendCreated(created: created);
  }

  Future<void> sendContactCard({
    required String id,
    String? cardType,
    String? title,
    String? subtitle,
    String? avatar,
  }) async {
    final cardId = id.trim();
    if (cardId.isEmpty) return;
    final buildConversationId = await _conversationIdForMessageBuild();
    final created = await _messageService.createCardForSend(
      conversationId: buildConversationId,
      id: cardId,
      cardType: cardType,
      title: title,
      subtitle: subtitle,
      avatar: avatar,
    );
    await _sendCreated(created: created);
  }

  Future<void> sendMessageBuild(String op, Map<String, dynamic> params) async {
    final buildConversationId = await _conversationIdForMessageBuild();
    final requestParams = <String, dynamic>{
      'conversationId': buildConversationId,
      ...params,
    };
    final created = await _messageService.createMessageBuildForSend(
      op,
      requestParams,
    );
    await _sendCreated(created: created);
  }

  Future<void> forwardMessages({
    required List<String> messageIds,
    required bool merge,
    required String title,
  }) async {
    final ids = messageIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
    if (ids.isEmpty) return;

    final sourceMessages = <Map<String, dynamic>>[];
    for (final id in ids) {
      final raw = await _messageService.getRawMessageById(id);
      if (raw != null && raw.isNotEmpty) {
        sourceMessages.add(raw);
      }
    }
    if (sourceMessages.isEmpty) {
      throw StateError('未找到可转发的原始消息');
    }

    await sendMessageBuild('create_forward', {
      'merge': merge,
      'title': title.trim().isNotEmpty ? title.trim() : '转发消息',
      'sourceMessages': sourceMessages,
    });
  }

  /// 失败文本消息：用新 client_msg 重建并再次发送，替换原列表项（保持位置）。
  Future<void> resendFailedText(String clientMsgId) async {
    final trimmedId = clientMsgId.trim();
    if (trimmedId.isEmpty) return;

    final idx = state.indexWhere((m) => m.clientMsgId == trimmedId);
    if (idx < 0) return;

    final old = state[idx];
    if (old.status != MessageStatus.failed) return;
    final content = old.content;
    if (content is! TextContent) return;
    final text = content.text.trim();
    if (text.isEmpty) return;

    final buildConversationId = await _conversationIdForMessageBuild();
    final created = await _messageService.createTextForSend(
      buildConversationId,
      text,
    );
    var optimistic = created.message;
    final me = _ref.read(currentUserProvider)?.userId ?? '';
    if (me.isNotEmpty && optimistic.senderId.isEmpty) {
      optimistic = optimistic.copyWith(senderId: me);
    }

    final replacement = optimistic.copyWith(status: MessageStatus.sending);
    final next = List<Message>.from(state);
    next[idx] = replacement;
    state = _timelineDisplayOrder(next);
    _watchSendTimeout(replacement.clientMsgId);

    try {
      final ack = await _sendPreparedWithTransientRetry(
        sdkMessage: created.sdkMessage,
        clientMsgId: replacement.clientMsgId,
      );
      if (ack['success'] == false) {
        _applySendFailure(replacement.clientMsgId, ack);
        return;
      }
      applySendAck(ack);
    } catch (error, stackTrace) {
      _logSendException(
        'resendFailedText',
        replacement.clientMsgId,
        error,
        stackTrace,
      );
      _applySendFailure(replacement.clientMsgId, {'reason': error.toString()});
    }
  }

  void applySendFailurePayload(Map<String, dynamic> failure) {
    final clientMsgId =
        (failure['clientMsgId'] ?? failure['client_msg_id'])
            ?.toString()
            .trim() ??
        '';
    if (clientMsgId.isEmpty) return;
    _applySendFailure(clientMsgId, failure);
  }

  void _watchSendTimeout(String clientMsgId) {
    final id = clientMsgId.trim();
    if (id.isEmpty) return;
    _sendTimeouts.remove(id)?.cancel();
    _sendTimeouts[id] = Timer(_sendUiTimeout, () {
      _sendTimeouts.remove(id);
      final stillSending = state.any(
        (m) => m.clientMsgId == id && m.status == MessageStatus.sending,
      );
      if (!stillSending) return;
      _applySendFailure(id, {'code': 'send_timeout', 'reason': '发送超时，可点击重发'});
    });
  }

  void _cancelSendTimeout(String clientMsgId) {
    final id = clientMsgId.trim();
    if (id.isEmpty) return;
    _sendTimeouts.remove(id)?.cancel();
  }

  void _cancelSmoothAck(String clientMsgId) {
    final id = clientMsgId.trim();
    if (id.isEmpty) return;
    _ackSmoothTimers.remove(id)?.cancel();
  }

  void _cancelResolvedSendTracking() {
    final sendingIds = {
      for (final m in state)
        if (m.status == MessageStatus.sending) m.clientMsgId.trim(),
    }..remove('');
    final timeoutIds = List<String>.from(_sendTimeouts.keys);
    for (final id in timeoutIds) {
      if (!sendingIds.contains(id)) {
        _cancelSendTimeout(id);
      }
    }
    final ackIds = List<String>.from(_ackSmoothTimers.keys);
    for (final id in ackIds) {
      if (!sendingIds.contains(id)) {
        _cancelSmoothAck(id);
      }
    }
  }

  Duration _nextAckSmoothDelay() {
    _ackSmoothResetTimer?.cancel();
    _ackSmoothResetTimer = Timer(const Duration(milliseconds: 180), () {
      _ackSmoothSlot = 0;
    });
    final slot = _ackSmoothSlot;
    if (_ackSmoothSlot < _ackSmoothMaxSlots) {
      _ackSmoothSlot += 1;
    }
    return Duration(milliseconds: slot * _ackSmoothStep.inMilliseconds);
  }

  void _applySendProgress(String clientMsgId, Map<String, dynamic> progress) {
    final id = clientMsgId.trim();
    if (id.isEmpty) return;
    final current = (progress['current'] as num?)?.toInt() ?? 0;
    final total = (progress['total'] as num?)?.toInt() ?? 0;
    final percentage = total > 0 ? (current / total).clamp(0.0, 1.0) : 0.0;
    state = _timelineDisplayOrder(
      state.map((m) {
        if (m.clientMsgId != id) return m;
        return m.copyWith(
          localUpload: LocalUploadState(
            current: current,
            total: total,
            percentage: percentage,
          ),
        );
      }).toList(),
    );
  }

  void _applySendFailure(String clientMsgId, Map<String, dynamic> failure) {
    final id = clientMsgId.trim();
    if (id.isEmpty) return;
    _cancelSendTimeout(id);
    _cancelSmoothAck(id);
    final reason = _sendFailureReason(failure);
    _logSendFailure(id, failure, reason: reason);
    state = _timelineDisplayOrder(
      state.map((m) {
        if (m.clientMsgId != id) return m;
        final previous = m.localUpload;
        return m.copyWith(
          status: MessageStatus.failed,
          localUpload: LocalUploadState(
            current: previous?.current ?? 0,
            total: previous?.total ?? 0,
            percentage: previous?.percentage ?? 0,
            error: reason.isEmpty ? 'send_failed' : reason,
          ),
        );
      }).toList(),
    );
  }

  Future<Map<String, dynamic>> _sendPreparedWithTransientRetry({
    required core.Message sdkMessage,
    required String clientMsgId,
  }) async {
    for (var attempt = 0; ; attempt += 1) {
      try {
        final ack = await _messageService.sendPreparedMessage(
          sdkMessage,
          onProgress: (payload) => _applySendProgress(clientMsgId, payload),
          onSuccess: applySendAck,
          onFailure: (payload) {
            if (!_isDatabaseLockedPayload(payload)) {
              _applySendFailure(clientMsgId, payload);
            }
          },
        );
        if (!_isDatabaseLockedPayload(ack) ||
            attempt >= _transientSendRetryDelays.length) {
          return ack;
        }
      } catch (error) {
        if (!_isDatabaseLockedText(error.toString()) ||
            attempt >= _transientSendRetryDelays.length) {
          rethrow;
        }
      }
      await Future<void>.delayed(_transientSendRetryDelays[attempt]);
    }
  }

  bool _isDatabaseLockedPayload(Map<String, dynamic> payload) {
    if (payload['success'] != false) return false;
    return _isDatabaseLockedText(_safeJsonForLog(payload));
  }

  bool _isDatabaseLockedText(String text) {
    return text.toLowerCase().contains('database is locked');
  }

  String _sendFailureReason(Map<String, dynamic> failure) {
    final reason = failure['reason']?.toString().trim();
    if (reason != null && reason.isNotEmpty) return reason;
    final message = failure['message']?.toString().trim();
    if (message != null && message.isNotEmpty) return message;
    final error = failure['error'];
    if (error is Map) {
      final errorMessage = error['message']?.toString().trim();
      if (errorMessage != null && errorMessage.isNotEmpty) {
        return errorMessage;
      }
      final code = error['code']?.toString().trim();
      if (code != null && code.isNotEmpty) return code;
    }
    final code = failure['code']?.toString().trim();
    if (code != null && code.isNotEmpty) return code;
    return 'send_failed';
  }

  void _logSendFailure(
    String clientMsgId,
    Map<String, dynamic> failure, {
    required String reason,
  }) {
    debugPrintSynchronously(
      '[flare-im] message.send failure '
      'conversationId=$conversationId '
      'clientMsgId=$clientMsgId '
      'reason=$reason '
      'payload=${_safeJsonForLog(failure)}',
    );
  }

  void _logSendException(
    String stage,
    String clientMsgId,
    Object error,
    StackTrace stackTrace,
  ) {
    debugPrintSynchronously(
      '[flare-im] $stage exception '
      'conversationId=$conversationId '
      'clientMsgId=$clientMsgId '
      'error=$error\n$stackTrace',
    );
  }

  void _logBuildException(String stage, Object error, StackTrace stackTrace) {
    debugPrintSynchronously(
      '[flare-im] $stage exception '
      'conversationId=$conversationId '
      'error=$error\n$stackTrace',
    );
  }

  void applySendAck(Map<String, dynamic> ack) {
    if (_isQueuedSendAck(ack)) return;
    final cid = ack['conversationId'] as String?;
    if (cid != null && cid != conversationId) return;
    final clientId = ack['clientMsgId'] as String?;
    final serverId = (ack['serverMsgId'] as String?)?.trim();
    // 缺省不视为失败；仅显式 success == false 时标失败（避免 JSON 未带字段时误伤）。
    final successFlag = ack['success'];
    final explicitFailure = successFlag == false;
    final clientTrim = clientId?.trim() ?? '';
    if (clientTrim.isEmpty && (serverId == null || serverId.isEmpty)) return;
    if (explicitFailure) {
      if (clientTrim.isNotEmpty) {
        _applySendFailure(clientTrim, ack);
        return;
      }
      _applySendAckNow(ack);
      return;
    }

    final trackingId = clientTrim.isNotEmpty ? clientTrim : serverId ?? '';
    _cancelSendTimeout(trackingId);
    _cancelSmoothAck(trackingId);
    final delay = _nextAckSmoothDelay();
    if (delay == Duration.zero) {
      _applySendAckNow(ack);
      return;
    }
    _ackSmoothTimers[trackingId] = Timer(delay, () {
      _ackSmoothTimers.remove(trackingId);
      _applySendAckNow(ack);
    });
  }

  bool _isQueuedSendAck(Map<String, dynamic> ack) {
    final cid = ack['conversationId']?.toString().trim() ?? '';
    if (cid.isNotEmpty && cid != conversationId) return false;
    final clientId = ack['clientMsgId']?.toString().trim() ?? '';
    if (clientId.isEmpty) return false;
    final serverId =
        (ack['serverMsgId'] ?? ack['serverId'])?.toString().trim() ?? '';
    final seq =
        (ack['conversationSeq'] as num?)?.toInt() ??
        (ack['seq'] as num?)?.toInt() ??
        0;
    if (serverId.isNotEmpty || seq > 0) return false;
    if (ack['success'] == false) {
      final raw = _safeJsonForLog(ack).toLowerCase();
      final error = ack['error'];
      final errorHasReason =
          error is Map &&
          ((error['code']?.toString().trim().isNotEmpty ?? false) ||
              (error['message']?.toString().trim().isNotEmpty ?? false));
      final errorCode = (ack['errorCode'] as num?)?.toInt() ?? 0;
      final hasFailureReason =
          (ack['reason']?.toString().trim().isNotEmpty ?? false) ||
          (ack['message']?.toString().trim().isNotEmpty ?? false) ||
          (ack['code']?.toString().trim().isNotEmpty ?? false) ||
          errorHasReason ||
          errorCode != 0;
      if (raw.contains('missing send ack result')) return true;
      return !hasFailureReason;
    }
    return true;
  }

  void _applySendAckNow(Map<String, dynamic> ack) {
    final clientId = ack['clientMsgId'] as String?;
    final serverId = (ack['serverMsgId'] as String?)?.trim();
    final seq = (ack['conversationSeq'] as num?)?.toInt();
    final successFlag = ack['success'];
    final explicitFailure = successFlag == false;
    final clientTrim = clientId?.trim() ?? '';
    final trackingId = clientTrim.isNotEmpty ? clientTrim : serverId ?? '';
    _cancelSendTimeout(trackingId);
    _cancelSmoothAck(trackingId);
    if (explicitFailure && clientTrim.isNotEmpty) {
      _logSendFailure(clientTrim, ack, reason: _sendFailureReason(ack));
    }

    bool matchesRow(Message m) {
      if (clientTrim.isNotEmpty && m.clientMsgId == clientTrim) return true;
      if (serverId != null && serverId.isNotEmpty && m.serverId == serverId) {
        return true;
      }
      return false;
    }

    Message? updatedMessage;
    state = _timelineDisplayOrder(
      state.map((m) {
        if (!matchesRow(m)) return m;
        if (explicitFailure) {
          updatedMessage = m.copyWith(status: MessageStatus.failed);
          return updatedMessage!;
        }
        updatedMessage = m.copyWith(
          serverId: (serverId != null && serverId.isNotEmpty)
              ? serverId
              : m.serverId,
          seq: seq ?? m.seq,
          clientMsgId: clientTrim.isNotEmpty ? clientTrim : m.clientMsgId,
          status: MessageStatus.sent,
        );
        return updatedMessage!;
      }).toList(),
    );
  }
}
