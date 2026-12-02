import 'dart:async';
import 'dart:convert';

import 'package:flare_core_flutter_app/application/bus/event_bus.dart';
import 'package:flare_core_flutter_app/application/providers/auth_state_provider.dart';
import 'package:flare_core_flutter_app/application/providers/conversation_state_provider.dart';
import 'package:flare_core_flutter_app/application/providers/service_providers.dart';
import 'package:flare_core_flutter_app/application/services/message_service.dart';
import 'package:flare_core_flutter_app/domain/entities/message.dart';
import 'package:flare_core_flutter_app/domain/value_objects/conversation_type.dart';
import 'package:flare_core_flutter_app/domain/value_objects/message_content.dart';
import 'package:flare_core_flutter_sdk/flare_core_flutter_sdk.dart' as core;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'message_sending.dart';

/// 单会话消息列表（分页由 [MessageListNotifier.loadMore] 维护）；IM 下行只经 EventBus 写入，UI 不触 SDK。
final messageProvider =
    StateNotifierProvider.family<MessageListNotifier, List<Message>, String>((
      ref,
      conversationId,
    ) {
      final messageService = ref.watch(messageServiceProvider);
      return MessageListNotifier(ref, messageService, conversationId.trim());
    });

class MessageListNotifier extends StateNotifier<List<Message>>
    with _MessageSending {
  MessageListNotifier(this._ref, this._messageService, String conversationId)
    : conversationId = conversationId.trim(),
      super([]);

  @override
  final Ref _ref;
  @override
  final MessageService _messageService;

  /// 已 trim，与路由/SDK 对齐。
  @override
  final String conversationId;

  Future<void> load({int limit = 50}) async {
    final messages = await _messageService.getMessages(
      conversationId: conversationId,
      limit: limit,
    );
    _replaceWithCoreSnapshot(messages);
  }

  Future<void> openTimeline({int limit = 50}) async {
    final messages = await _messageService.openConversationTimeline(
      conversationId: conversationId,
      limit: limit,
    );
    _replaceWithCoreSnapshot(messages);
  }

  void applyCoreSnapshot(List<Message> snapshot) {
    final fetched = snapshot
        .where((message) => message.conversationId.trim() == conversationId)
        .toList(growable: false);
    _replaceWithCoreSnapshot(fetched);
  }

  void _replaceWithCoreSnapshot(List<Message> snapshot) {
    state = _reapplyPeerReadToMessages(
      _coreSnapshotPreservingUnresolvedLocal(snapshot),
    );
    _cancelResolvedSendTracking();
  }

  /// 核心时间线视图的增量：删 `remove` 里的行键，原位替换 `upsert`，`prepend` 放最前、
  /// `append` 放最后，再按时间线顺序排列（`reorder` 因此不用单独处理）。
  /// 行键使用核心 timelineKey；ACK 显式迁移本地行身份。
  void applyCoreTimelineDelta({
    List<Message> prepend = const [],
    List<Message> append = const [],
    List<Message> upsert = const [],
    List<String> remove = const [],
  }) {
    bool scoped(Message message) =>
        message.conversationId.trim() == conversationId;
    if (prepend.isEmpty && append.isEmpty && upsert.isEmpty && remove.isEmpty) {
      return;
    }
    final removed = remove.toSet();
    final upserts = {
      for (final message in upsert.where(scoped)) _rowKey(message): message,
    };
    final next = [
      ...prepend.where(scoped),
      for (final message in state)
        if (!removed.contains(_rowKey(message)))
          upserts[_rowKey(message)] ?? message,
      ...append.where(scoped),
    ];
    state = _reapplyPeerReadToMessages(_timelineDisplayOrder(next));
    _cancelResolvedSendTracking();
  }

  static String _rowKey(Message message) {
    return stableTimelineSortKey(message);
  }

  void mergeIncomingMessages(List<Message> incoming) {
    if (incoming.isEmpty) return;
    final scoped = incoming
        .where((message) => message.conversationId.trim() == conversationId)
        .toList(growable: false);
    if (scoped.isEmpty) return;

    final next = List<Message>.from(state);
    for (final message in scoped) {
      final existingIndex = _incomingMessageIndex(next, message);
      if (existingIndex >= 0) {
        next[existingIndex] = _mergeServerMessage(next[existingIndex], message);
      } else {
        next.add(message);
      }
    }

    state = _reapplyPeerReadToMessages(_timelineDisplayOrder(next));
    _cancelResolvedSendTracking();
  }

  bool containsClientMessage(String clientMsgId) {
    final id = clientMsgId.trim();
    if (id.isEmpty) return false;
    return state.any((message) => message.clientMsgId.trim() == id);
  }

  /// 下行同步 + 重新拉取本地列表（`IMClient::sync_messages`）
  Future<void> refreshFromServer({int limit = 50}) async {
    final lastSeq = state.fold<int>(
      0,
      (current, message) => message.seq > current ? message.seq : current,
    );
    await _messageService.syncMessages(
      conversationId: conversationId,
      lastSeq: lastSeq,
      limit: limit,
    );
    await load(limit: limit);
  }

  /// 会话读位 + 列表未读清零（`conversation.mark_read`）
  Future<void> markFullyReadAtTop() async {
    if (state.isEmpty) {
      _ref
          .read(conversationProvider.notifier)
          .applyUnreadPatch(conversationId, 0);
      return;
    }
    final topSeq = state.fold<int>(
      0,
      (current, message) => message.seq > current ? message.seq : current,
    );
    if (topSeq > 0) {
      await _ref
          .read(conversationProvider.notifier)
          .markAsRead(conversationId, topSeq);
    } else {
      _ref
          .read(conversationProvider.notifier)
          .applyUnreadPatch(conversationId, 0);
    }
  }

  Future<void> loadMore({int limit = 50}) async {
    if (state.isEmpty) return;
    // state 是展示顺序：旧 -> 新。翻页要从最旧的已落库 seq 往前拉。
    var beforeSeq = 0;
    for (final m in state) {
      if (m.seq > 0) {
        beforeSeq = m.seq;
        break;
      }
    }
    if (beforeSeq <= 0) return;

    final messages = await _messageService.getMessages(
      conversationId: conversationId,
      beforeSeq: beforeSeq,
      limit: limit,
    );
    if (messages.isEmpty) return;

    final seenSeq = <int>{
      for (final m in state)
        if (m.seq > 0) m.seq,
    };
    final olderPage = <Message>[];
    for (final m in messages) {
      if (m.seq > 0 && seenSeq.contains(m.seq)) continue;
      if (m.seq > 0) seenSeq.add(m.seq);
      olderPage.add(m);
    }
    if (olderPage.isEmpty) return;
    state = _reapplyPeerReadToMessages(
      _timelineDisplayOrder([...olderPage, ...state]),
    );
    _cancelResolvedSendTracking();
  }

  /// 对端已读回执：以会话序列 [readSeq] 为唯一读位标准；己方发送且回执来自对方时升级为 [MessageStatus.read]（双勾）。
  void applyReadReceipt({required int readSeq, String? readerUserId}) {
    if (readSeq <= 0) return;
    final self = _ref.read(currentUserProvider)?.userId.trim() ?? '';

    state = state.map((m) {
      final mSeq = m.seq;
      if (mSeq <= 0 || mSeq > readSeq) return m;

      var next = m.copyWith(isRead: true);
      final isOwn = self.isNotEmpty && m.senderId == self;
      final reader = readerUserId?.trim() ?? '';
      // 显式 `userId` 且非己方 -> 双勾。未带回执人 id 时按单聊已读回执处理（仍升级己方消息）。
      final fromPeer = reader.isEmpty || reader != self;
      if (isOwn &&
          fromPeer &&
          m.status != MessageStatus.failed &&
          m.status != MessageStatus.sending) {
        next = next.copyWith(status: MessageStatus.read);
      }
      return next;
    }).toList();
  }

  int _peerReadSeqForConversation() {
    for (final c in _ref.read(conversationProvider)) {
      if (c.conversationId == conversationId) return c.peerReadSeq;
    }
    return 0;
  }

  /// 会话列表已含 `peerReadSeq` 时，冷启动拉库也能显示己方双勾（对齐 Tauri 打开会话）。
  @override
  List<Message> _reapplyPeerReadToMessages(List<Message> list) {
    final peer = _peerReadSeqForConversation();
    if (peer <= 0) return list;
    final me = _ref.read(currentUserProvider)?.userId;
    return list
        .map(
          (m) => _maybePromoteOwnMessageReadByPeerSeq(
            m,
            selfUserId: me,
            peerReadSeq: peer,
          ),
        )
        .toList();
  }

  List<Message> _coreSnapshotPreservingUnresolvedLocal(List<Message> incoming) {
    final next = List<Message>.from(_coreMessageSnapshot(incoming));
    for (final message in state) {
      if (!_shouldPreserveUnresolvedLocal(message)) continue;
      final cid = message.conversationId.trim();
      if (cid.isNotEmpty && cid != conversationId) continue;
      if (_incomingMessageIndex(next, message) >= 0) continue;
      next.add(message);
    }
    return _timelineDisplayOrder(next);
  }

  bool _shouldPreserveUnresolvedLocal(Message message) {
    final clientMsgId = message.clientMsgId.trim();
    if (clientMsgId.isEmpty) return false;
    if (message.status == MessageStatus.sending ||
        message.status == MessageStatus.failed) {
      return true;
    }
    return message.source == MessageSource.local &&
        message.serverId.trim().isEmpty &&
        message.seq <= 0;
  }

  Future<void> recall(String messageId) async {
    await _messageService.recallMessage(conversationId, messageId);
    applyRecallNotice(messageId);
  }

  /// 仅合并下行撤回态（不再调用 SDK）。
  void applyRecallNotice(String messageId) {
    final id = messageId.trim();
    if (id.isEmpty) return;
    state = state.map((m) {
      if (m.serverId == id || m.clientMsgId == id) {
        return m.copyWith(isRecalled: true);
      }
      return m;
    }).toList();
  }

  Future<void> deleteByServerId(String messageId) async {
    await _messageService.deleteMessage(conversationId, messageId);
    state = state
        .where((m) => m.serverId != messageId && m.clientMsgId != messageId)
        .toList();
  }

  Future<void> deleteForSelf(String messageId) async {
    await _messageService.deleteForSelf(messageId);
    state = state
        .where((m) => m.serverId != messageId && m.clientMsgId != messageId)
        .toList();
  }

  Future<void> deleteForEveryone(String messageId) async {
    await _messageService.deleteForEveryone(messageId);
    state = state
        .where((m) => m.serverId != messageId && m.clientMsgId != messageId)
        .toList();
  }

  Future<void> editOwnText(String serverMessageId, String newText) async {
    await _messageService.editTextByMessageId(serverMessageId, newText);
    state = state.map((m) {
      if (m.serverId != serverMessageId) return m;
      return m.copyWith(content: TextContent(newText), isEdited: true);
    }).toList();
  }

  Future<void> editOwnRichDoc({
    required String serverMessageId,
    required String format,
    required String source,
  }) async {
    final nextContent = await _messageService.editRichDocByMessageId(
      messageId: serverMessageId,
      format: format,
      source: source,
    );
    state = state.map((m) {
      if (m.serverId != serverMessageId) return m;
      return m.copyWith(content: nextContent, isEdited: true);
    }).toList();
  }

  /// 与 SDK 库内 [apply_reaction_change] 一致；供下行 [MessageReactionChangedEvent] 与本地乐观更新共用。
  void applyReactionChanged({
    required String serverMsgId,
    required String userId,
    required String emoji,
    required int action,
  }) {
    final id = serverMsgId.trim();
    if (id.isEmpty) return;
    state = state.map((m) {
      if (m.serverId != id) return m;
      final rx = applyReactionDelta(m.reactions, userId, emoji, action);
      return m.copyWith(reactions: rx);
    }).toList();
  }

  Future<void> addReaction(String messageId, String emoji) async {
    await _messageService.addReaction(messageId, emoji);
    final me = _ref.read(currentUserProvider)?.userId.trim() ?? '';
    if (me.isNotEmpty) {
      applyReactionChanged(
        serverMsgId: messageId,
        userId: me,
        emoji: emoji,
        action: 1,
      );
    }
  }

  Future<void> removeReaction(String messageId, String emoji) async {
    await _messageService.removeReaction(messageId, emoji);
    final me = _ref.read(currentUserProvider)?.userId.trim() ?? '';
    if (me.isNotEmpty) {
      applyReactionChanged(
        serverMsgId: messageId,
        userId: me,
        emoji: emoji,
        action: 2,
      );
    }
  }

  Future<List<Message>> searchInServer(
    String keyword, {
    required List<core.MessageSearchKind> kinds,
    int limit = 30,
  }) {
    return _messageService.searchMessages(
      keyword,
      conversationId: conversationId,
      kinds: kinds,
      limit: limit,
    );
  }
}

List<Message> _coreMessageSnapshot(List<Message> incoming) {
  return _timelineDisplayOrder(
    incoming
        .where((message) => message.conversationId.trim().isNotEmpty)
        .toList(growable: false),
  );
}

List<Message> _withPendingMessage(List<Message> current, Message pending) {
  final existingIndex = _incomingMessageIndex(current, pending);
  if (existingIndex >= 0) {
    final next = List<Message>.from(current);
    next[existingIndex] = pending;
    return _timelineDisplayOrder(next);
  }
  return _timelineDisplayOrder([...current, pending]);
}

int _incomingMessageIndex(List<Message> current, Message incoming) {
  final serverId = incoming.serverId.trim();
  if (serverId.isNotEmpty) {
    final index = current.indexWhere((m) => m.serverId.trim() == serverId);
    if (index >= 0) return index;
  }

  final clientMsgId = incoming.clientMsgId.trim();
  if (clientMsgId.isNotEmpty) {
    final index = current.indexWhere(
      (m) =>
          m.clientMsgId.trim() == clientMsgId &&
          m.seq == 0 &&
          m.source == MessageSource.local &&
          m.conversationId == incoming.conversationId &&
          m.senderId == incoming.senderId,
    );
    if (index >= 0) return index;
  }

  final timelineKey = incoming.timelineKey.trim();
  if (timelineKey.isNotEmpty) {
    final index = current.indexWhere(
      (m) => m.timelineKey.trim() == timelineKey,
    );
    if (index >= 0) return index;
  }

  final seq = incoming.seq;
  if (seq > 0) {
    final index = current.indexWhere((m) => m.seq == seq);
    if (index >= 0) return index;
  }

  return -1;
}

Message _mergeServerMessage(Message existing, Message incoming) {
  return incoming.copyWith(
    isRead: incoming.isRead || existing.isRead,
    reactions: incoming.reactions ?? existing.reactions,
    localUpload: incoming.localUpload ?? existing.localUpload,
  );
}

List<Message> _timelineDisplayOrder(List<Message> messages) {
  final next = List<Message>.from(messages);
  next.sort(_compareMessagesForTimelineAsc);
  return next;
}

int _compareMessagesForTimelineAsc(Message left, Message right) {
  final leftSeq = left.seq;
  final rightSeq = right.seq;
  if (leftSeq > 0 && rightSeq > 0) {
    return _compareInts(leftSeq, rightSeq) ??
        _compareDateTimes(left.timestamp, right.timestamp) ??
        _compareTimelineKeys(left, right);
  }

  final leftPending = _isLocalPendingForTimeline(left);
  final rightPending = _isLocalPendingForTimeline(right);
  if (leftPending != rightPending && (leftSeq > 0 || rightSeq > 0)) {
    return leftPending ? 1 : -1;
  }

  return _compareDateTimes(_timelineSortTime(left), _timelineSortTime(right)) ??
      _compareInts(leftSeq, rightSeq) ??
      _compareTimelineKeys(left, right);
}

bool _isLocalPendingForTimeline(Message message) {
  return message.seq == 0 &&
      message.source == MessageSource.local &&
      message.status == MessageStatus.sending;
}

DateTime _timelineSortTime(Message message) {
  if (message.seq > 0) return message.timestamp;
  return message.clientTimestamp.isAfter(message.timestamp)
      ? message.clientTimestamp
      : message.timestamp;
}

int? _compareInts(int left, int right) {
  final value = left.compareTo(right);
  return value == 0 ? null : value;
}

int? _compareDateTimes(DateTime left, DateTime right) {
  final value = left.compareTo(right);
  return value == 0 ? null : value;
}

int _compareTimelineKeys(Message left, Message right) {
  final leftKey = stableTimelineSortKey(left);
  final rightKey = stableTimelineSortKey(right);
  return leftKey.compareTo(rightKey);
}

String stableTimelineSortKey(Message message) {
  final timeline = message.timelineKey.trim();
  if (timeline.isNotEmpty) return timeline;
  final server = message.serverId.trim();
  if (server.isNotEmpty) return 's:$server';
  final client = message.clientMsgId.trim();
  if (client.isNotEmpty) return 'c:$client';
  return 't:${message.timestamp.millisecondsSinceEpoch}:${message.senderId}';
}

/// action：`1` = ADD，`2` = REMOVE（与 proto `ReactionAction` 一致）。
List<Reaction>? applyReactionDelta(
  List<Reaction>? current,
  String userId,
  String emoji,
  int action,
) {
  const addAction = 1;
  const removeAction = 2;
  final uid = userId.trim();
  final em = emoji.trim();
  if (uid.isEmpty || em.isEmpty) return current;
  if (action != addAction && action != removeAction) return current;

  final list = current == null ? <Reaction>[] : List<Reaction>.from(current);
  final isRemove = action == removeAction;
  final idx = list.indexWhere((r) => r.emoji == em);

  if (idx >= 0) {
    final r = list[idx];
    final uids = List<String>.from(r.userIds);
    if (isRemove) {
      uids.removeWhere((u) => u == uid);
    } else if (!uids.contains(uid)) {
      uids.add(uid);
    }
    if (uids.isEmpty) {
      list.removeAt(idx);
    } else {
      list[idx] = Reaction(emoji: r.emoji, userIds: uids, count: uids.length);
    }
  } else if (!isRemove) {
    list.add(Reaction(emoji: em, userIds: [uid], count: 1));
  }

  if (list.isEmpty) return null;
  return list;
}

/// 己方消息且 `seq <= peerReadSeq` 时显示已读（双勾）。
Message _maybePromoteOwnMessageReadByPeerSeq(
  Message msg, {
  required String? selfUserId,
  required int peerReadSeq,
}) {
  final self = selfUserId?.trim() ?? '';
  if (self.isEmpty || msg.senderId != self) return msg;
  if (msg.seq <= 0 || peerReadSeq < msg.seq) return msg;
  if (msg.status == MessageStatus.failed ||
      msg.status == MessageStatus.sending) {
    return msg;
  }
  return msg.copyWith(status: MessageStatus.read, isRead: true);
}
