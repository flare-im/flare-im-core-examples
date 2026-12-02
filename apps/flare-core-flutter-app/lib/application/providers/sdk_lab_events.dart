part of 'sdk_lab_provider.dart';

final class _SdkLabEventListener extends core.FlareImEventListener {
  const _SdkLabEventListener(this.record);

  final void Function(String domain, String name, Map<String, Object?> payload)
  record;

  @override
  void onInitializing(core.LifecycleEvent event) =>
      _lifecycle('initializing', event);

  @override
  void onInitialized(core.LifecycleEvent event) =>
      _lifecycle('initialized', event);

  @override
  void onInitFailed(core.LifecycleEvent event) =>
      _lifecycle('init_failed', event);

  @override
  void onLoginSucceeded(core.LifecycleEvent event) =>
      _lifecycle('login_succeeded', event);

  @override
  void onLoginFailed(core.LifecycleEvent event) =>
      _lifecycle('login_failed', event);

  @override
  void onLoggedOut(core.LifecycleEvent event) =>
      _lifecycle('logged_out', event);

  @override
  void onDisposed(core.LifecycleEvent event) => _lifecycle('disposed', event);

  @override
  void onConnectionStatusChanged(core.ConnectionStatus event) => record(
    'connection',
    'status',
    SdkModelMapper.connectionStatusJsonFromCore(event),
  );

  @override
  void onMessageReceived(core.MessageReceivedEvent event) {
    record('message', 'received', {
      'message': SdkModelMapper.messageJsonFromCore(event.message),
    });
  }

  @override
  void onMessageReceivedBatch(core.MessageReceivedBatchEvent event) {
    record('message', 'received_batch', {'count': event.messages.length});
  }

  @override
  void onMessageSendAck(core.MessageSendAckEvent event) {
    record('message', 'send_ack', {
      'ack': SdkModelMapper.sendAckJsonFromCore(event.ack),
    });
  }

  @override
  void onMessageSendFailed(core.MessageSendFailedEvent event) {
    record(
      'message',
      'send_failed',
      SdkModelMapper.sendFailureJsonFromCore(event),
    );
  }

  @override
  void onMessageRecalled(core.MessageMutationEvent event) =>
      _mutation('recalled', event);

  @override
  void onMessageEdited(core.MessageMutationEvent event) =>
      _mutation('edited', event);

  @override
  void onMessageDeleted(core.MessageMutationEvent event) =>
      _mutation('deleted', event);

  @override
  void onMessageReadReceipt(core.ReadReceiptEvent event) {
    record('message', 'read_receipt', {
      'conversationId': event.conversationId,
      'userId': event.userId,
      'readSeq': event.readSeq,
    });
  }

  @override
  void onMessageReactionChanged(core.ReactionChangedEvent event) {
    record('message', 'reaction_changed', {
      'conversationId': event.conversationId,
      'serverMsgId': event.serverMsgId,
      'userId': event.userId,
      'emoji': event.emoji,
      'action': event.action,
    });
  }

  @override
  void onInputStatusChanged(core.TypingEvent event) {
    record('message', 'typing', {
      'conversationId': event.conversationId,
      'userId': event.userId,
      'typing': event.typing,
    });
  }

  @override
  void onTypingAggregateChanged(core.TypingAggregateEvent event) {
    record('message', 'typing_aggregate', {
      'conversationId': event.conversationId,
      'typingUserIds': event.typingUserIds,
      'typingCount': event.typingCount,
    });
  }

  @override
  void onMessageRetentionExpired(core.MessageMutationEvent event) =>
      _mutation('retention_expired', event);

  @override
  void onMessagePinned(core.MessageMutationEvent event) =>
      _mutation('pinned', event);

  @override
  void onMessageUnpinned(core.MessageMutationEvent event) =>
      _mutation('unpinned', event);

  @override
  void onMessagePluginStateChanged(core.MessageMutationEvent event) =>
      _mutation('plugin_state_changed', event);

  @override
  void onNewConversation(core.ConversationEvent event) =>
      _conversation('created', event);

  @override
  void onConversationChanged(core.ConversationEvent event) =>
      _conversation('updated', event);

  @override
  void onTotalUnreadMessageCountChanged(core.ConversationEvent event) =>
      _conversation('unread_count_changed', event);

  @override
  void onConversationDeleted(core.ConversationEvent event) =>
      _conversation('deleted', event);

  @override
  void onViewUpdated(core.ViewUpdate event) {
    record('view', 'updated', {
      'viewId': event.viewId,
      'kind': event.kind,
      'viewType': event.snapshot?.viewType ?? event.delta?.viewType,
    });
  }

  @override
  void onSyncServerStart(core.SyncEvent event) => _sync('started', event);

  @override
  void onSyncServerFinish(core.SyncEvent event) => _sync('finished', event);

  @override
  void onSyncServerFailed(core.SyncEvent event) => _sync('failed', event);

  @override
  void onSyncProgress(core.ProgressEvent event) =>
      _progress('sync', 'progress', event);

  @override
  void onUploadProgress(core.ProgressEvent event) =>
      _progress('media', 'upload_progress', event);

  @override
  void onDownloadProgress(core.ProgressEvent event) =>
      _progress('media', 'download_progress', event);

  @override
  void onPluginRealtime(core.PluginRealtimeEvent event) {
    record('plugin', 'realtime', {
      'pluginId': event.pluginId,
      'packetType': event.packetType,
      'conversationId': event.conversationId,
      'deliveryId': event.deliveryId,
    });
  }

  @override
  void onPluginCatalogChanged(core.PluginCatalogChangedEvent event) {
    record('plugin', 'catalog_changed', {'version': event.version});
  }

  @override
  void onPluginCapabilityRequest(core.PluginCapabilityRequestEvent event) {
    record('plugin', 'capability_request', {
      'requestId': event.requestId,
      'method': event.method,
    });
  }

  @override
  void onPluginBundleEvent(core.PluginBundleEvent event) {
    record('plugin', 'bundle_event', {
      'sessionId': event.sessionId,
      'close': event.close,
    });
  }

  @override
  void onExtensionEvent(core.ExtensionEvent event) {
    record('extension', event.eventType, {'source': event.source});
  }

  /// Title and body are message previews: only the identity and the decision
  /// are recorded.
  @override
  void onNotificationPresent(core.NotificationPresentation event) {
    record('notification', 'present', {
      'collapseId': event.collapseId,
      'conversationId': event.conversationId,
      'seq': event.seq,
      'count': event.count,
      'sound': event.sound,
      'channel': event.channel,
      'surface': event.surface,
    });
  }

  @override
  void onNotificationClear(core.NotificationClearEvent event) {
    record('notification', 'clear', {
      'collapseIds': event.collapseIds,
      'all': event.all,
    });
  }

  @override
  void onNotificationBadge(core.NotificationBadgeEvent event) {
    record('notification', 'badge', {'count': event.count});
  }

  void _lifecycle(String name, core.LifecycleEvent event) {
    record('lifecycle', name, SdkModelMapper.lifecycleJsonFromCore(event));
  }

  void _conversation(String name, core.ConversationEvent event) {
    record('conversation', name, {
      'conversationId': event.conversationId,
      'unreadCount': event.unreadCount,
    });
  }

  void _mutation(String name, core.MessageMutationEvent event) {
    record('message', name, {
      'conversationId': event.conversationId,
      'messageId': event.messageId,
      'serverMsgId': event.serverMsgId,
    });
  }

  void _sync(String name, core.SyncEvent event) {
    record('sync', name, SdkModelMapper.syncJsonFromCore(event));
  }

  void _progress(String domain, String name, core.ProgressEvent event) {
    record(domain, name, SdkModelMapper.progressJsonFromCore(event));
  }
}
