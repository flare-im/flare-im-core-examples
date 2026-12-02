import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flare_core_flutter_app/application/providers/auth_state_provider.dart';
import 'package:flare_core_flutter_app/application/providers/sdk_provider.dart';
import 'package:flare_core_flutter_app/infrastructure/mappers/sdk_model_mapper.dart';
import 'package:flare_core_flutter_app/infrastructure/sdk/flare_core_sdk_wrapper.dart';
import 'package:flare_core_flutter_sdk/flare_core_flutter_sdk.dart' as core;
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'sdk_lab_events.dart';
part 'sdk_lab_operations.dart';
part 'sdk_lab_models.dart';
part 'sdk_lab_builder_payloads.dart';

final sdkLabProvider = StateNotifierProvider<SdkLabNotifier, SdkLabSnapshot>((
  ref,
) {
  return SdkLabNotifier(ref);
});

class SdkLabNotifier extends StateNotifier<SdkLabSnapshot> {
  SdkLabNotifier(this._ref) : super(const SdkLabSnapshot()) {
    final sdk = _ref.read(sdkWrapperProvider);
    _subscription = sdk.addEventListener(_SdkLabEventListener(_appendEvent));
    _ref.onDispose(() {
      _subscription?.unsubscribe();
      _subscription = null;
    });
  }

  static const _maxEvents = 80;
  static const _maxFailures = 40;

  final Ref _ref;
  core.EventSubscription? _subscription;

  Future<void> refresh() async {
    state = state.copyWith(loading: true, clearError: true);
    final sdk = _ref.read(sdkWrapperProvider);
    final userId = _currentUserId();
    final failures = [...state.failures];

    Future<T> capture<T>(
      String operation,
      T fallback,
      Future<T> Function() action,
    ) async {
      try {
        return await action();
      } catch (error) {
        failures.insert(0, _failureFromError(operation, error));
        return fallback;
      }
    }

    final diagnostics = await capture(
      'diagnostics.snapshot',
      <String, Object?>{},
      sdk.diagnosticsSnapshot,
    );
    final capabilities = await capture(
      'capabilities.list',
      <String, Object?>{},
      sdk.listCapabilities,
    );
    final mediaCache = await capture(
      'media.cache_stats',
      <String, Object?>{},
      sdk.mediaCacheStats,
    );
    final builderOperations = await capture(
      'message_builder.catalog',
      const <Map<String, Object?>>[],
      sdk.listMessageBuildOperations,
    );
    final presence = userId.isEmpty
        ? <String, Object?>{}
        : await capture(
            'presence.get',
            <String, Object?>{},
            () => sdk.getUserPresence(userId),
          );

    state = state.copyWith(
      loading: false,
      diagnostics: diagnostics,
      capabilities: capabilities,
      mediaCache: mediaCache,
      builderOperations: builderOperations,
      presence: presence,
      failures: _trimFailures(failures),
    );
  }

  Future<void> clearMediaCache() {
    return runOperation('media.clear_cache', (sdk) async {
      await sdk.clearMediaCache();
      return sdk.mediaCacheStats();
    });
  }

  Future<void> setMediaCacheMaxBytes() {
    return runOperation('media.set_cache_max_bytes', (sdk) async {
      await sdk.setMediaCacheMaxBytes(256 * 1024 * 1024);
      return sdk.mediaCacheStats();
    });
  }

  Future<void> setUserDownloadSubfolder() {
    return runOperation('media.set_user_download_subfolder', (sdk) async {
      await sdk.setUserDownloadSubfolder('flare-sdk-lab');
      final folder = await sdk.getUserDownloadSubfolder();
      return {'subfolder': folder};
    });
  }

  Future<void> getUserDownloadSubfolder() {
    return runOperation('media.get_user_download_subfolder', (sdk) async {
      final folder = await sdk.getUserDownloadSubfolder();
      return {'subfolder': folder};
    });
  }

  Future<void> uploadMediaPath(String path, {required String kind}) {
    return runOperation('media.upload_$kind', (sdk) async {
      final trimmed = path.trim();
      if (trimmed.isEmpty) {
        throw ArgumentError.value(path, 'path', 'must not be empty');
      }
      return switch (kind) {
        'image' => sdk.uploadImage(trimmed),
        'video' => sdk.uploadVideo(trimmed),
        _ => sdk.uploadFile(trimmed),
      };
    });
  }

  Future<void> uploadBytesSample() {
    return runOperation('media.upload_bytes', (sdk) {
      final bytes = utf8.encode(
        'Flare Flutter SDK Lab bytes ${DateTime.now().toIso8601String()}',
      );
      return sdk.uploadBytes(
        bytes: Uint8List.fromList(bytes),
        fileName: 'flare-sdk-lab.txt',
        mimeType: 'text/plain',
      );
    });
  }

  Future<void> getMediaUrl(String mediaId) {
    return runOperation('media.get_url', (sdk) {
      return sdk.getMediaUrl(_requiredText(mediaId, 'mediaId'));
    });
  }

  Future<void> getTempDownloadUrl(String fileId) {
    return runOperation('media.temp_download_url', (sdk) {
      return sdk.getTempDownloadUrl(_requiredText(fileId, 'fileId'));
    });
  }

  Future<void> resolveMediaAccess(String fileId) {
    return runOperation('media.resolve_access', (sdk) {
      return sdk.resolveMediaAccess(_requiredText(fileId, 'fileId'));
    });
  }

  Future<void> cacheRemoteMedia(String fileId) {
    return runOperation('media.cache_remote', (sdk) {
      return sdk.cacheRemoteMedia(_requiredText(fileId, 'fileId'));
    });
  }

  Future<void> downloadFileToDownloads({
    required String downloadKey,
    required String displayFileName,
    String? sourcePath,
    String? sourceUrl,
    String? remoteFileId,
  }) {
    return runOperation('media.download_file_to_downloads', (sdk) async {
      final normalizedSourcePath = _optionalText(sourcePath);
      final normalizedSourceUrl = _optionalText(sourceUrl);
      final normalizedRemoteFileId = _optionalText(remoteFileId);
      if (normalizedSourcePath == null &&
          normalizedSourceUrl == null &&
          normalizedRemoteFileId == null) {
        throw ArgumentError(
          'sourcePath, sourceUrl, or remoteFileId must be provided',
        );
      }
      final path = await sdk.downloadFileToDownloads(
        downloadKey: _requiredText(downloadKey, 'downloadKey'),
        displayFileName: _requiredText(displayFileName, 'displayFileName'),
        sourcePath: normalizedSourcePath,
        sourceUrl: normalizedSourceUrl,
        remoteFileId: normalizedRemoteFileId,
      );
      return {'path': path};
    });
  }

  Future<void> getUserDownloadSavedPath(String downloadKey) {
    return runOperation('media.user_download_get_saved_path', (sdk) async {
      final path = await sdk.getUserDownloadSavedPath(
        _requiredText(downloadKey, 'downloadKey'),
      );
      return {'path': path};
    });
  }

  Future<void> deleteUserDownloadRecord(String downloadKey) {
    return runOperation('media.user_download_delete_record', (sdk) async {
      await sdk.deleteUserDownloadRecord(
        _requiredText(downloadKey, 'downloadKey'),
      );
      return {'deleted': true};
    });
  }

  Future<void> cancelUserFileDownload(String downloadKey) {
    return runOperation('media.cancel_user_file_download', (sdk) async {
      final cancelled = await sdk.cancelUserFileDownload(
        _requiredText(downloadKey, 'downloadKey'),
      );
      return {'cancelled': cancelled};
    });
  }

  Future<void> getCurrentUserPresence() {
    return runOperation('presence.get', (sdk) async {
      final userId = _requireCurrentUserId();
      return sdk.getUserPresence(userId);
    });
  }

  Future<void> batchGetCurrentUserPresence() {
    return runOperation('presence.batch_get', (sdk) async {
      final userId = _requireCurrentUserId();
      return sdk.batchGetUserPresence([userId]);
    });
  }

  Future<void> subscribeCurrentUserPresence() {
    return runOperation('presence.subscribe', (sdk) async {
      final userId = _requireCurrentUserId();
      await sdk.subscribeUserPresence([userId]);
      return {
        'subscribedUserIds': [userId],
      };
    });
  }

  Future<void> syncConversationSummaries() {
    return runOperation('sync.conversation_summaries', (sdk) async {
      await sdk.syncConversationSummaries();
      return {'queued': true};
    });
  }

  Future<void> renewAccessToken({int ttlSecs = 3600}) {
    return runOperation('auth.update_access_token', (sdk) async {
      // 客户端不再签发：SDK 托管 token 由核心到期前自动刷新；应用托管形态请在登录页粘贴 token。
      final userId = _requireCurrentUserId();
      throw StateError(
        'access token for $userId is issued and refreshed by the SDK via the gateway (ttl hint $ttlSecs ignored); '
        'paste a backend-issued token on the login screen to apply one manually',
      );
    });
  }

  Future<void> listRawConversations() {
    return runOperation('conversation.list_raw', (sdk) async {
      final items = await sdk.getRawConversations();
      return {
        'count': items.length,
        'items': items
            .map(SdkModelMapper.conversationJsonFromCore)
            .toList(growable: false),
      };
    });
  }

  Future<void> listConversationsPaginated() {
    return runOperation('conversation.list_paginated', (sdk) async {
      final items = await sdk.getConversationsPaginated(limit: 20);
      return {
        'count': items.length,
        'items': items
            .map(SdkModelMapper.conversationJsonFromCore)
            .toList(growable: false),
      };
    });
  }

  Future<void> runBuilderOperation(String op, String payloadJson) {
    return runOperation('message_builder.$op', (sdk) async {
      final payload = _resolveTemplatePayload(
        _decodePayloadJson(payloadJson),
        currentUserId: _currentUserId(),
      );
      return sdk.messageBuildJson(payload);
    });
  }

  Future<void> runTemplateOperation(String templateId, String payloadJson) {
    return runOperation(templateId, (sdk) async {
      final payload = _resolveTemplatePayload(
        _decodePayloadJson(payloadJson),
        currentUserId: _currentUserId(),
      );
      switch (templateId) {
        case 'conversation.bootstrap_home':
          final snapshot = await sdk.bootstrapHomeTimeline(
            conversationLimit: _payloadInt(payload, 'conversationLimit', 50),
          );
          return {
            'conversations': snapshot.conversations
                .map(SdkModelMapper.conversationJsonFromCore)
                .toList(growable: false),
            'totalUnread': snapshot.totalUnread,
            'syncState': snapshot.syncState.name,
          };
        case 'conversation.open_timeline':
          final snapshot = await sdk.openConversationTimeline(
            conversationId: _requiredPayloadString(payload, 'conversationId'),
            messageLimit: _payloadInt(payload, 'messageLimit', 30),
          );
          return {
            'conversation': snapshot.conversation == null
                ? null
                : SdkModelMapper.conversationJsonFromCore(
                    snapshot.conversation!,
                  ),
            'messages': snapshot.messages
                .map(SdkModelMapper.messageJsonFromCore)
                .toList(growable: false),
            'hasMore': snapshot.hasMore,
          };
        case 'conversation.get_or_create_group_by_user_ids':
          final conversation = await sdk.getOrCreateGroupConversationByUserIds(
            _payloadStringList(payload, 'userIds'),
            displayName: _payloadOptionalString(payload, 'displayName'),
          );
          return SdkModelMapper.conversationJsonFromCore(conversation);
        case 'conversation.get_multiple':
          final items = await sdk.getMultipleConversations(
            _payloadStringList(payload, 'conversationIds'),
          );
          return {
            'count': items.length,
            'items': items
                .map(SdkModelMapper.conversationJsonFromCore)
                .toList(growable: false),
          };
        case 'message.build_raw':
          return sdk.messageBuildJson(payload);
        case 'message.send_no_oss':
          return sdk.sendMessageNoOss(payload);
        case 'message.get':
          return sdk.getMessageJson(payload);
        case 'message.get_raw':
          return sdk.getRawMessageJson(payload);
        case 'message.mark_read_and_burn':
        case 'message.edit_rich_doc_by_message_id':
        case 'message.pin':
        case 'message.unpin':
        case 'message.mark_with_color':
        case 'message.unmark_by_message_id':
          return sdk.messageCommandJson(
            templateId.substring('message.'.length),
            payload,
          );
        case 'rich_doc.normalize_markdown':
          return sdk.normalizeRichDocFromMarkdown(
            _payloadString(payload, 'markdown'),
          );
        case 'rich_doc.normalize_html':
          return sdk.normalizeRichDocFromHtml(_payloadString(payload, 'html'));
        case 'rich_doc.normalize_doc_json':
          return sdk.normalizeRichDocFromDocJson(
            _payloadString(payload, 'docJson'),
          );
        case 'media.get_url':
          return sdk.getMediaUrl(
            _requiredPayloadString(payload, 'mediaId'),
            expiresIn: _payloadInt(payload, 'expiresIn', 3600),
          );
        case 'media.temp_download_url':
          return sdk.getTempDownloadUrl(
            _requiredPayloadString(payload, 'fileId'),
            expiresIn: _payloadInt(payload, 'expiresIn', 3600),
          );
        case 'media.resolve_access':
          return sdk.resolveMediaAccess(
            _requiredPayloadString(payload, 'fileId'),
            expiresIn: _payloadInt(payload, 'expiresIn', 3600),
          );
        case 'media.cache_remote':
          return sdk.cacheRemoteMedia(
            _requiredPayloadString(payload, 'fileId'),
            expiresIn: _payloadInt(payload, 'expiresIn', 3600),
          );
        case 'media.user_download_get_saved_path':
          final path = await sdk.getUserDownloadSavedPath(
            _requiredPayloadString(payload, 'downloadKey'),
          );
          return {'path': path};
        case 'media.user_download_delete_record':
          await sdk.deleteUserDownloadRecord(
            _requiredPayloadString(payload, 'downloadKey'),
          );
          return {'deleted': true};
        case 'media.cancel_user_file_download':
          final cancelled = await sdk.cancelUserFileDownload(
            _requiredPayloadString(payload, 'downloadKey'),
          );
          return {'cancelled': cancelled};
        case 'media.download_file_to_downloads':
          final path = await sdk.downloadFileToDownloads(
            downloadKey: _requiredPayloadString(payload, 'downloadKey'),
            displayFileName: _requiredPayloadString(payload, 'displayFileName'),
            sourcePath: _payloadOptionalString(payload, 'sourcePath'),
            sourceUrl: _payloadOptionalString(payload, 'sourceUrl'),
            remoteFileId: _payloadOptionalString(payload, 'remoteFileId'),
            expiresIn: _payloadInt(payload, 'expiresIn', 3600),
          );
          return {'path': path};
        case 'presence.batch_get':
          return sdk.batchGetUserPresence(
            _payloadStringList(payload, 'userIds'),
          );
        case 'capability.dispatch':
          return sdk.dispatchCapability(payload);
        case 'connection.get_status':
          return SdkModelMapper.connectionStatusJsonFromCore(
            await sdk.connectionStatus(),
          );
        case 'connection.reconnect_now':
          await sdk.reconnectNow();
          return {'requested': true};
        case 'diagnostics.runtime_health':
          return sdk.runtimeHealth();
        case 'sdk.heartbeat_effective_interval':
          return sdk.heartbeatEffectiveInterval();
        case 'sdk.set_heartbeat_nat_timeout':
          return sdk.setHeartbeatNatTimeout(
            _payloadOptionalInt(payload, 'natTimeoutSecs'),
          );
        case 'sdk.current_user_id':
          return {'userId': await sdk.currentUserId()};
        case 'sdk.session_active':
          final diagnostics = await sdk.diagnosticsSnapshot();
          return {
            'sessionActive': diagnostics['sessionActive'],
            'connected': diagnostics['connected'],
            'connectionPhase': diagnostics['connectionPhase'],
          };
        default:
          throw ArgumentError.value(
            templateId,
            'templateId',
            'unknown template',
          );
      }
    });
  }

  Future<void> dispatchCapabilityProbe() {
    return runOperation('capability.dispatch', (sdk) async {
      final userId = _currentUserId();
      return sdk.dispatchCapability({
        'capabilityId': 'sdk.lab.probe',
        'payload': const <String, Object?>{},
        if (userId.isNotEmpty) 'userId': userId,
      });
    });
  }

  Future<void> disconnect() {
    return runOperation('connection.disconnect', (sdk) async {
      await sdk.disconnect();
      return {'disconnected': true};
    });
  }

  Future<void> connectionStatusProbe() {
    return runOperation('connection.get_status', (sdk) async {
      return SdkModelMapper.connectionStatusJsonFromCore(
        await sdk.connectionStatus(),
      );
    });
  }

  Future<void> reconnectNow() {
    return runOperation('connection.reconnect_now', (sdk) async {
      await sdk.reconnectNow();
      return {'requested': true};
    });
  }

  Future<void> runtimeHealth() {
    return runOperation('diagnostics.runtime_health', (sdk) {
      return sdk.runtimeHealth();
    });
  }

  Future<void> heartbeatEffectiveInterval() {
    return runOperation('sdk.heartbeat_effective_interval', (sdk) {
      return sdk.heartbeatEffectiveInterval();
    });
  }

  Future<void> setHeartbeatNatTimeout() {
    return runOperation('sdk.set_heartbeat_nat_timeout', (sdk) {
      return sdk.setHeartbeatNatTimeout(60);
    });
  }

  Future<void> unsubscribeAllEvents() {
    return runOperation('events.unsubscribe_all', (sdk) async {
      await sdk.unsubscribeAllEvents();
      return {'unsubscribedAll': true};
    });
  }

  Future<void> uninit() {
    return runOperation('sdk.uninit', (sdk) async {
      await sdk.uninit();
      return {'uninitialized': true};
    });
  }

  Future<void> hardReset() {
    return runOperation('sdk.hard_reset', (sdk) async {
      await sdk.resetSdk();
      return {'hardReset': true};
    });
  }

  void clearLogs() {
    state = state.copyWith(
      events: const <SdkLabEventEntry>[],
      failures: const <SdkLabFailureEntry>[],
      lastResult: SdkLabOperationResult(
        operation: 'sdk_lab.clear_logs',
        timestamp: DateTime.now(),
        value: const {'cleared': true},
      ),
    );
  }

  Future<void> runOperation(
    String operation,
    Future<Object?> Function(SdkWrapper sdk) action,
  ) async {
    state = state.copyWith(runningOperation: operation, clearError: true);
    final sdk = _ref.read(sdkWrapperProvider);
    try {
      final value = await action(sdk);
      final result = SdkLabOperationResult(
        operation: operation,
        timestamp: DateTime.now(),
        value: value,
      );
      state = state.copyWith(clearRunningOperation: true, lastResult: result);
      if (_shouldRefreshAfter(operation)) {
        await refresh();
        state = state.copyWith(lastResult: result);
      }
    } catch (error) {
      final failure = _failureFromError(operation, error);
      state = state.copyWith(
        clearRunningOperation: true,
        error: failure.message,
        failures: _trimFailures([failure, ...state.failures]),
        lastResult: SdkLabOperationResult(
          operation: operation,
          timestamp: failure.timestamp,
          value: failure.toJson(),
        ),
      );
    }
  }

  void _appendEvent(String domain, String name, Map<String, Object?> payload) {
    if (!mounted) return;
    final entry = SdkLabEventEntry(
      domain: domain,
      name: name,
      timestamp: DateTime.now(),
      payload: payload,
    );
    state = state.copyWith(
      events: [entry, ...state.events].take(_maxEvents).toList(growable: false),
    );
  }

  String _currentUserId() => _ref.read(currentUserProvider)?.userId ?? '';

  String _requireCurrentUserId() {
    final userId = _currentUserId().trim();
    if (userId.isEmpty) {
      throw StateError('SDK Lab operation requires an active logged-in user.');
    }
    return userId;
  }

  bool _shouldRefreshAfter(String operation) {
    return operation.startsWith('media.') ||
        operation.startsWith('capability.') ||
        operation.startsWith('presence.') ||
        operation.startsWith('message.') ||
        operation.startsWith('message_builder.') ||
        operation.startsWith('rich_doc.') ||
        operation.startsWith('auth.') ||
        operation.startsWith('conversation.') ||
        operation.startsWith('connection.') ||
        operation.startsWith('diagnostics.') ||
        operation.startsWith('sdk.');
  }

  List<SdkLabFailureEntry> _trimFailures(List<SdkLabFailureEntry> failures) {
    return failures.take(_maxFailures).toList(growable: false);
  }
}

SdkLabFailureEntry _failureFromError(String operation, Object error) {
  if (error is core.FlareSdkException) {
    return SdkLabFailureEntry(
      operation: error.operation ?? operation,
      code: error.code,
      message: error.message,
      details: {'details': _jsonSafe(error.details)},
      timestamp: DateTime.now(),
      cause: error.toString(),
    );
  }
  return SdkLabFailureEntry(
    operation: operation,
    code: error.runtimeType.toString(),
    message: error.toString(),
    timestamp: DateTime.now(),
    cause: error.toString(),
  );
}

Map<String, dynamic> _decodePayloadJson(String payloadJson) {
  final decoded = jsonDecode(payloadJson);
  if (decoded is! Map) {
    throw ArgumentError.value(
      payloadJson,
      'payloadJson',
      'expected JSON object',
    );
  }
  return _jsonObject(decoded);
}

Map<String, dynamic> _jsonObject(Map source) {
  return source.map<String, dynamic>(
    (key, value) => MapEntry(key.toString(), _jsonValue(value)),
  );
}

Object? _jsonValue(Object? value) {
  if (value is Map) return _jsonObject(value);
  if (value is Iterable) return value.map(_jsonValue).toList(growable: false);
  return value;
}

Map<String, dynamic> _resolveTemplatePayload(
  Map<String, dynamic> source, {
  required String currentUserId,
}) {
  return source.map<String, dynamic>(
    (key, value) => MapEntry(
      key,
      _resolveTemplateValue(value, currentUserId: currentUserId),
    ),
  );
}

Object? _resolveTemplateValue(Object? value, {required String currentUserId}) {
  if (value is String) {
    return value.replaceAll('{{currentUserId}}', currentUserId);
  }
  if (value is Map) {
    return value.map<String, Object?>(
      (key, item) => MapEntry(
        key.toString(),
        _resolveTemplateValue(item, currentUserId: currentUserId),
      ),
    );
  }
  if (value is Iterable) {
    return value
        .map(
          (item) => _resolveTemplateValue(item, currentUserId: currentUserId),
        )
        .toList(growable: false);
  }
  return value;
}

String _payloadString(Map<String, dynamic> payload, String key) {
  final value = payload[key];
  if (value == null) return '';
  return '$value';
}

String _requiredPayloadString(Map<String, dynamic> payload, String key) {
  final value = _payloadString(payload, key).trim();
  if (value.isEmpty) {
    throw ArgumentError.value(payload[key], key, 'must not be empty');
  }
  return value;
}

String? _payloadOptionalString(Map<String, dynamic> payload, String key) {
  final value = payload[key];
  if (value == null) return null;
  final text = '$value'.trim();
  return text.isEmpty ? null : text;
}

int _payloadInt(Map<String, dynamic> payload, String key, int fallback) {
  final value = payload[key];
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

int? _payloadOptionalInt(Map<String, dynamic> payload, String key) {
  if (!payload.containsKey(key) || payload[key] == null) return null;
  return _payloadInt(payload, key, 0);
}

List<String> _payloadStringList(Map<String, dynamic> payload, String key) {
  final value = payload[key];
  if (value is Iterable) {
    return value
        .map((item) => '$item'.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
  }
  final single = '$value'.trim();
  return single.isEmpty || single == 'null' ? const <String>[] : [single];
}

String _requiredText(String value, String name) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError.value(value, name, 'must not be empty');
  }
  return trimmed;
}

String? _optionalText(String? value) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return trimmed;
}

Object? _jsonSafe(Object? value) {
  if (value == null || value is num || value is bool || value is String) {
    return value;
  }
  if (value is Map) {
    return value.map<String, Object?>(
      (key, item) => MapEntry(key.toString(), _jsonSafe(item)),
    );
  }
  if (value is Iterable) {
    return value.map(_jsonSafe).toList(growable: false);
  }
  return value.toString();
}
