import 'dart:async';
import 'dart:convert';

import 'package:flare_core_flutter_app/infrastructure/mappers/sdk_model_mapper.dart';
import 'package:flare_core_flutter_lifecycle/flare_core_flutter_lifecycle.dart'
    show FlareCoreFlutter, FlutterPlatformLifecycleSource;
import 'package:flare_core_flutter_push/flare_core_flutter_push.dart';
import 'package:flare_core_flutter_sdk/flare_core_flutter_sdk.dart' as core;
import 'package:flutter/foundation.dart';

/// Initialization options, including the build's Core endpoints.
part 'sdk_media_operations.dart';
part 'sdk_message_operations.dart';
part 'sdk_payload_codec.dart';

final class SdkConfig {
  const SdkConfig({
    required this.endpoints,
    this.app,
    this.tlsCaCertPath,
    this.tlsCaCert,
    this.dataUrl,
    this.tenantId = '0',
  });

  /// The address group passed as `sdkConfig.endpoints`.
  final Map<String, Object?> endpoints;

  /// The `app` keys the build decides (channel, the language it shows); the
  /// platform fills the rest.
  final Map<String, Object?>? app;

  final String? tlsCaCertPath;

  /// 内联信任 CA（PEM 或 base64 DER）：QUIC / wss 连自建 CA 签发证书的服务端时必配。
  final String? tlsCaCert;
  final String? dataUrl;
  final String tenantId;

  /// The core init overlay. Connect tokens are SDK-managed (`auth: {}`): the
  /// core issues and refreshes them through its configured API address.
  Map<String, Object?> toInitConfig() {
    final tlsCaCertPath = this.tlsCaCertPath?.trim() ?? '';
    final tlsCaCert = this.tlsCaCert?.trim() ?? '';
    final dataUrl = this.dataUrl?.trim() ?? '';
    final tenantId = this.tenantId.trim();
    final app = this.app;
    return {
      'endpoints': endpoints,
      if (app != null && app.isNotEmpty) 'app': app,
      'tenantId': tenantId.isEmpty ? '0' : tenantId,
      if (tlsCaCertPath.isNotEmpty) 'tlsCaCertPath': tlsCaCertPath,
      if (tlsCaCert.isNotEmpty) 'tlsCaCert': tlsCaCert,
      'auth': <String, Object?>{},
      if (dataUrl.isNotEmpty) 'dataUrl': dataUrl,
    };
  }
}

/// Creates the core client initialized with an init overlay.
typedef SdkClientFactory =
    Future<core.FlareImClient> Function(Map<String, Object?> initConfig);

/// The Flutter client: the plugin installs the platform lifecycle (device
/// network, foreground state, app version) with the client's init.
Future<core.FlareImClient> createFlutterCoreClient(
  Map<String, Object?> initConfig,
) => FlareCoreFlutter.createClient(initConfig);

/// Thin app facade over the generated `flare_core_flutter_sdk` client.
final class SdkWrapper with _SdkMediaOperations, _SdkMessageOperations {
  /// [client] is an already created client (tests); otherwise the first
  /// [init] creates one with [createClient].
  SdkWrapper({core.FlareImClient? client, SdkClientFactory? createClient})
    : _clientOrNull = client,
      _createClient = createClient ?? createFlutterCoreClient,
      _appInfo = client == null && createClient == null
          ? FlutterPlatformLifecycleSource().appInfo
          : null;

  core.FlareImClient? _clientOrNull;
  final SdkClientFactory _createClient;

  /// The installed package's facts for `app`; null for a client handed in,
  /// which brings its own.
  final Future<core.PlatformAppInfo?> Function()? _appInfo;

  /// Listeners added before the client exists; attached when [init] creates it.
  final List<_PendingSubscription> _pendingListeners = [];

  @override
  core.FlareImClient get _client =>
      _clientOrNull ?? (throw StateError('Flare SDK is not initialized'));

  bool _initialized = false;
  String _currentUserId = '';
  String _tenantId = '0';

  /// The last initialization overlay, used to deduplicate host initialization.
  Map<String, Object?>? _lastInitConfig;
  String? _dataUrl;
  Map<String, Object?>? _nativeEventSubscription;

  bool get isInitialized => _initialized;

  Future<void> _initTail = Future<void>.value();

  /// One at a time: the sign-in, a resumed session and the update center each
  /// ask for it, and a second caller must not create a second client.
  Future<void> init(SdkConfig config) {
    final run = _initTail.then((_) => _init(config));
    _initTail = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> _init(SdkConfig config) async {
    final initConfig = core.platformInitConfig(
      config.toInitConfig(),
      await _appInfo?.call(),
    );
    final last = _lastInitConfig;
    if (_initialized &&
        last != null &&
        jsonEncode(last) == jsonEncode(initConfig)) {
      return;
    }
    _tenantId = '${initConfig['tenantId']}';
    _dataUrl = initConfig['dataUrl'] as String?;
    debugPrint(
      'flare sdk init '
      'tenant=$_tenantId dataUrl=${_dataUrl ?? ''}',
    );
    final existing = _clientOrNull;
    if (existing == null) {
      _clientOrNull = await _createClient(
        Map<String, Object?>.from(initConfig),
      );
      _attachPendingListeners();
    } else {
      if (_initialized) {
        await _cancelNativeEventSubscription();
        await existing.uninit();
      }
      await existing.hardReset();
      _initialized = false;
      _currentUserId = '';
      await existing.init({
        'environment': kReleaseMode ? 'production' : 'development',
        'sdkConfig': initConfig,
      });
    }
    _lastInitConfig = initConfig;
    await _ensureNativeEventSubscription();
    _initialized = true;
  }

  /// 本地半段登录：开库 + 装配引擎，不连网。热启动据此先本地出图。
  Future<void> prepareLocal(String userId) async {
    _currentUserId = userId;
    debugPrint(
      'flare sdk prepare user=$userId tenant=$_tenantId dataUrl=${_dataUrl ?? ''}',
    );
    await _client.prepare({'userId': userId});
  }

  /// 网络半段：建立连接。热启动在后台调用。
  ///
  /// Failures the link recovers from by itself (no network, unreachable
  /// access points, overload) still return success: the core keeps the
  /// session and reconnects. Whether the app is online is read from
  /// `connection://status` only; an error here is a terminal one.
  Future<void> connectRemote(String userId, String? token) async {
    debugPrint('flare sdk connect user=$userId');
    final explicit = token?.trim() ?? '';
    await _client.connect({
      'userId': userId,
      if (explicit.isNotEmpty) 'token': explicit,
    });
    final dataRoot = await _client.diagnostics.getDataRoot();
    final currentUser = await _client.currentUserId();
    debugPrint(
      'flare sdk login ready nativeDataRoot=${dataRoot.dataRoot} '
      'currentUser=${currentUser.userId}',
    );
  }

  Future<void> login(String userId, [String? token]) async {
    await prepareLocal(userId);
    await connectRemote(userId, token);
  }

  Future<void> updateAccessToken(String accessToken, {String? tenantId}) {
    return _client.updateAccessToken({
      'accessToken': accessToken,
      'tenantId': tenantId ?? _tenantId,
    });
  }

  Future<void> logout() async {
    await _client.logout();
    _currentUserId = '';
  }

  Future<void> dispose() async {
    _pendingListeners.clear();
    final client = _clientOrNull;
    if (client == null) return;
    await _cancelNativeEventSubscription();
    await client.dispose();
    _initialized = false;
    _currentUserId = '';
  }

  /// Adds [listener]; before the client exists it is attached once [init]
  /// creates it.
  core.EventSubscription addEventListener(core.FlareImEventListener listener) {
    final client = _clientOrNull;
    if (client != null) return client.events.addEventListener(listener);
    final pending = _PendingSubscription(listener, _pendingListeners);
    _pendingListeners.add(pending);
    return pending;
  }

  void _attachPendingListeners() {
    final client = _clientOrNull;
    if (client == null) return;
    final pending = List.of(_pendingListeners);
    _pendingListeners.clear();
    for (final subscription in pending) {
      subscription.attach(
        client.events.addEventListener(subscription.listener),
      );
    }
  }

  Future<String> currentUserId() async {
    if (_currentUserId.isNotEmpty) return _currentUserId;
    final result = await _client.currentUserId();
    return result.userId;
  }

  /// The core's current `connection://status` (`idle` without a session).
  Future<core.ConnectionStatus> connectionStatus() =>
      _client.connection.getStatus();

  /// The connection notice's "retry now": the core starts a round at once.
  Future<void> reconnectNow() => _client.connection.reconnectNow();

  /// The core bridge the update runtime's `update.*` routes and states use.
  core.NativeBridge get bridge => (_client as core.DefaultFlareImClient).bridge;

  /// 系统推送的宿主：令牌、权限、远程推送、点击与角标都交给这个客户端。
  FlarePushHost pushHost() => CorePushHost(_client);

  /// 屏幕上的会话（null：没有），它的新消息在前台不再提醒。不等登录、不等网络；客户端还没建出来时不报，
  /// 登录后再报一次。
  Future<void> setNotificationFocus(String? conversationId) async {
    final client = _clientOrNull;
    if (client == null) return;
    await client.notification.setFocus(
      core.SetNotificationFocusRequest(conversationId: conversationId),
    );
  }

  /// 用户级通知设置（勿扰时段、预览、多设备），同一账号的所有设备共用一份；要已登录。
  Future<core.UserNotificationSettings?> notificationSettings() async =>
      (await _client.notification.getSettings()).value;

  /// Like every listener here, one added before the client exists is attached once [init]
  /// creates it.
  core.EventSubscription onNotificationSettingsUpdated(
    void Function() refresh,
  ) => addEventListener(_NotificationSettingsListener(refresh));

  /// 部分更新用户级通知设置，返回存好的完整设置；基于的版本过期时整次被拒。
  Future<core.UserNotificationSettings> updateNotificationSettings(
    core.UpdateUserNotificationSettingsRequest request,
  ) => _client.notification.updateSettings(request);

  String sdkVersionSync() => 'flare_core_flutter_sdk';

  Future<Map<String, dynamic>> diagnosticsSnapshot() async {
    final sdkVersion = await _client.diagnostics.getSdkVersion();
    final ffiVersion = await _client.diagnostics.getFfiContractVersion();
    final dataRoot = await _client.diagnostics.getDataRoot();
    final runtimeHealth = await _client.diagnostics.getRuntimeHealth();
    final connected = await _client.isConnected();
    final sessionActive = await _client.sessionActive();
    final status = await connectionStatus();
    var conversationCount = 0;
    String? conversationListError;
    try {
      conversationCount = (await getConversations()).length;
    } catch (e) {
      conversationListError = '$e';
    }
    return {
      'sdkVersion': sdkVersion.version,
      'ffiContract': ffiVersion.version,
      'nativeDataRoot': dataRoot.dataRoot,
      'runtimeHealth': _runtimeHealthJson(runtimeHealth),
      'connected': connected,
      'sessionActive': sessionActive,
      'connectionPhase': status.phase.name,
      'endpointRevision': status.endpointRevision,
      'protocol': status.protocol,
      'developmentMode': status.developmentMode,
      'currentUserId': _currentUserId,
      'conversationCount': conversationCount,
      'conversationListError': ?conversationListError,
      'tenantId': _tenantId,
      'dataUrl': _dataUrl,
    };
  }

  Future<Map<String, dynamic>> listCapabilities() async {
    return _dynamicMap(await _client.capabilities.listCapabilities({}));
  }

  Future<Map<String, dynamic>> dispatchCapability(
    Map<String, Object?> request,
  ) async {
    return _dynamicMap(await _client.capabilities.dispatchCapability(request));
  }

  Future<List<Map<String, Object?>>> listMessageBuildOperations() async {
    final response = await _client.messageBuilder
        .listSupportedBuildOperations();
    return response.entries
        .map(
          (entry) => <String, Object?>{
            'op': entry.op.name,
            'method': entry.method,
            'requestType': entry.requestType,
            'contentType': entry.contentType.name,
            'messageType': entry.messageType,
            'summary': entry.summary,
            'stability': entry.stability,
          },
        )
        .toList(growable: false);
  }

  Future<void> syncConversationSummaries() {
    return _client.sync.syncConversationSummaries();
  }

  Future<Map<String, dynamic>> getUserPresence(String userId) async {
    return SdkModelMapper.presenceJson(
      await _client.presence.getUserPresence({
        'userIds': [userId],
      }),
    );
  }

  Future<void> disconnect() => _client.connection.disconnect();

  Future<Map<String, dynamic>> runtimeHealth() async {
    return _runtimeHealthJson(await _client.diagnostics.getRuntimeHealth());
  }

  Future<Map<String, dynamic>> heartbeatEffectiveInterval() async {
    return _heartbeatIntervalJson(await _client.heartbeatEffectiveInterval());
  }

  Future<Map<String, dynamic>> setHeartbeatNatTimeout(int? timeoutSecs) async {
    await _client.setHeartbeatNatTimeout(
      core.SetHeartbeatNatTimeoutRequest(natTimeoutSecs: timeoutSecs),
    );
    return heartbeatEffectiveInterval();
  }

  Future<void> unsubscribeEvents(Map<String, Object?> request) {
    return _client.events.unsubscribe(request);
  }

  Future<void> unsubscribeAllEvents() => _client.events.unsubscribeAll();

  Future<void> uninit() async {
    await _cancelNativeEventSubscription();
    await _client.uninit();
    _initialized = false;
    _currentUserId = '';
  }

  Future<void> resetSdk() async {
    await _cancelNativeEventSubscription();
    await _client.hardReset();
    _initialized = false;
    _currentUserId = '';
  }

  Future<void> _ensureNativeEventSubscription() async {
    if (_nativeEventSubscription != null) return;
    final subscription = await _client.events.subscribeEventsBatch({});
    _nativeEventSubscription = Map<String, Object?>.from(subscription);
    debugPrint(
      'flare sdk native event subscription=batch '
      'subscription=${subscription['subscription'] ?? subscription['subscriptionId'] ?? ''} '
      'context=${subscription['context'] ?? ''}',
    );
  }

  Future<void> _cancelNativeEventSubscription() async {
    final subscription = _nativeEventSubscription;
    if (subscription == null) return;
    _nativeEventSubscription = null;
    try {
      await _client.events.unsubscribe(subscription);
      debugPrint(
        'flare sdk native event subscription cancelled '
        'subscription=${subscription['subscription'] ?? subscription['subscriptionId'] ?? ''}',
      );
    } catch (e, st) {
      debugPrint('flare sdk native event unsubscribe failed: $e\n$st');
    }
  }

  Future<List<core.Conversation>> getConversations() async {
    final result = await _client.conversations.listConversations();
    final items = result.conversations;
    debugPrint(
      'flare sdk conversation.list items=${items.length} '
      'first=${items.isEmpty ? '' : items.first.conversationId}',
    );
    return items;
  }

  Future<List<core.Conversation>> getConversationsIncludingArchived() async {
    final result = await _client.conversations
        .listConversationsIncludingArchived();
    return result.conversations;
  }

  Future<List<core.Conversation>> getConversationsByQuery(
    core.ConversationListQuery query,
  ) async {
    final response = await _client.conversations.listConversationsByQuery(
      query,
    );
    return response.conversations;
  }

  Future<List<core.Conversation>> getRawConversations() async {
    final response = await _client.conversations.listRawConversations();
    return response.conversations;
  }

  Future<List<core.Conversation>> getConversationsPaginated({
    String? cursor,
    int limit = 50,
  }) async {
    final response = await _client.conversations.listConversationsPaginated({
      'cursor': cursor,
      'limit': limit,
    });
    return response.conversations;
  }

  Future<core.HomeTimelineSnapshot> bootstrapHomeTimeline({
    int conversationLimit = 50,
  }) async {
    return _client.conversations.bootstrapHomeTimeline(
      core.BootstrapHomeTimelineRequest(conversationLimit: conversationLimit),
    );
  }

  Future<core.ConversationTimelineSnapshot> openConversationTimeline({
    required String conversationId,
    int messageLimit = 30,
  }) async {
    return _client.conversations.openConversationTimeline(
      core.OpenConversationTimelineRequest(
        conversationId: conversationId,
        messageLimit: messageLimit,
      ),
    );
  }

  Future<core.ViewOpenResponse> openConversationListView({
    int conversationLimit = 100,
  }) {
    return _client.views.openConversationList(
      core.OpenConversationListViewRequest(
        conversationLimit: conversationLimit,
      ),
    );
  }

  Future<core.ViewOpenResponse> openTimelineView({
    required String conversationId,
    int messageLimit = 50,
  }) {
    return _client.views.openTimeline(
      core.OpenTimelineViewRequest(
        conversationId: conversationId,
        messageLimit: messageLimit,
      ),
    );
  }

  Future<core.ViewOpenResponse> timelineViewSnapshot(String viewId) {
    return _client.views.timelineSnapshot(
      core.TimelineViewRequest(viewId: viewId),
    );
  }

  Future<core.CloseViewResponse> closeView(String viewId) {
    return _client.views.close(core.CloseViewRequest(viewId: viewId));
  }

  Future<List<core.Conversation>> getMultipleConversations(
    List<String> conversationIds,
  ) async {
    final response = await _client.conversations.getMultipleConversations({
      'conversationIds': conversationIds,
    });
    return response.conversations;
  }

  Future<core.Conversation?> getConversation(String conversationId) async {
    final result = await _client.conversations.getConversation({
      'conversationId': conversationId,
    });
    return result.conversation;
  }

  Future<core.Conversation> getConversationOne(
    String sourceId,
    String conversationType,
  ) async {
    return _client.conversations.getOrCreateConversation({
      'sourceId': sourceId,
      'conversationType': conversationType,
    });
  }

  Future<core.Conversation> getOrCreateGroupConversationByUserIds(
    List<String> userIds, {
    String? displayName,
  }) async {
    return _client.conversations.getOrCreateGroupConversationByUserIds({
      'userIds': userIds,
      'displayName': displayName,
    });
  }

  Future<void> conversationDelete(String conversationId) {
    return _client.conversations.deleteConversation({
      'conversationId': conversationId,
    });
  }

  Future<void> conversationSetPinned(String conversationId, bool pinned) {
    return _client.conversations.setConversationPinned({
      'conversationId': conversationId,
      'pinned': pinned,
    });
  }

  Future<void> conversationSetMuted(String conversationId, bool muted) {
    return _client.conversations.setConversationMuted({
      'conversationId': conversationId,
      'muted': muted,
    });
  }

  Future<void> conversationSetNotifyAll(String conversationId, bool enabled) {
    return _client.conversations.setConversationNotifyAll({
      'conversationId': conversationId,
      'enabled': enabled,
    });
  }

  Future<void> conversationSetArchived(String conversationId, bool archived) {
    return _client.conversations.setConversationArchived({
      'conversationId': conversationId,
      'archived': archived,
    });
  }

  Future<void> conversationMarkUnread(String conversationId) {
    return _client.conversations.markConversationUnread({
      'conversationId': conversationId,
    });
  }

  Future<void> conversationMarkRead(String conversationId, int readSeq) {
    return _client.conversations.markConversationRead({
      'conversationId': conversationId,
      'readSeq': readSeq,
    });
  }

  Future<void> conversationUpdateDraft(String conversationId, String? draft) {
    return _client.conversations.updateConversationDraft(
      core.UpdateConversationDraftRequest(
        conversationId: conversationId,
        draft: draft,
      ),
    );
  }

  Future<void> clearLocalChatHistory(String conversationId) {
    return _client.conversations.clearLocalChatHistory({
      'conversationId': conversationId,
    });
  }

  Future<void> syncConversation(String conversationId) {
    return _client.sync.syncConversation({'conversationId': conversationId});
  }

  Future<List<core.Message>> getMessages({
    required String conversationId,
    required int beforeSeq,
    required int limit,
  }) async {
    final result = await _client.messages.listMessages(
      core.ListMessagesRequest(
        conversationId: conversationId,
        beforeSeq: beforeSeq,
        limit: limit,
      ),
    );
    return result.messages;
  }

  Future<void> syncMessages(
    String conversationId, {
    int lastSeq = 0,
    int limit = 50,
  }) {
    return _client.sync.syncMessages({
      'conversationId': conversationId,
      'lastSeq': lastSeq,
      'limit': limit,
    });
  }

  Future<void> subscribeUserPresence(List<String> userIds) {
    return _client.presence.subscribeUserPresence({'userIds': userIds});
  }

  /// 业务端推送用户资料(名称/头像)到本地身份缓存。读路径(消息/会话)批量 join
  /// 缓存渲染当前身份;缓存 miss 回退消息内嵌的发送时快照。业务同步好友/群成员时调用。
  Future<void> upsertUserProfiles(List<Map<String, String>> profiles) {
    final sanitized = profiles
        .map(
          (p) => {
            'userId': (p['userId'] ?? '').trim(),
            'nickname': p['nickname'] ?? '',
            'avatarUrl': p['avatarUrl'] ?? '',
          },
        )
        .where((p) => (p['userId'] as String).isNotEmpty)
        .toList();
    if (sanitized.isEmpty) return Future<void>.value();
    return _client.user.upsertUserProfiles({'profiles': sanitized});
  }

  Future<Map<String, dynamic>> batchGetUserPresence(
    List<String> userIds,
  ) async {
    final page = await _client.presence.batchGetUserPresence({
      'userIds': userIds,
    });
    return {
      'presences': page.presences.map(SdkModelMapper.presenceJson).toList(),
    };
  }

  /// The initialization overlay includes the platform's app metadata.
  @visibleForTesting
  Map<String, Object?>? get lastInitConfigForTest => _lastInitConfig;
}

final class _NotificationSettingsListener extends core.FlareImEventListener {
  _NotificationSettingsListener(this._refresh);

  final void Function() _refresh;

  @override
  void onNotificationSettingsUpdated(
    core.NotificationSettingsUpdatedEvent event,
  ) => _refresh();
}

/// A listener added before the client existed; [attach] binds it to the
/// client's subscription once there is one.
final class _PendingSubscription implements core.EventSubscription {
  _PendingSubscription(this.listener, this._queue);

  final core.FlareImEventListener listener;
  final List<_PendingSubscription> _queue;
  core.EventSubscription? _attached;
  bool _cancelled = false;

  @override
  Object get id => _attached?.id ?? identityHashCode(this);

  void attach(core.EventSubscription subscription) {
    if (_cancelled) {
      subscription.unsubscribe();
      return;
    }
    _attached = subscription;
  }

  @override
  void unsubscribe() {
    _cancelled = true;
    _queue.remove(this);
    _attached?.unsubscribe();
    _attached = null;
  }
}
