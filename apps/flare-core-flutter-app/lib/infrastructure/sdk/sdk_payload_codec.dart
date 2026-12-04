part of 'flare_core_sdk_wrapper.dart';

Map<String, dynamic> _richDocNormalizedJson(core.RichDocV2Normalized value) {
  return {
    'docJson': value.docJson,
    'contentSchema': value.contentSchema,
    'version': value.version,
    'plainText': value.plainText,
    'searchText': value.searchText,
    'renderHints': _dynamicMap(value.renderHints),
    'inputFormat': value.inputFormat,
    'sourcePayload': value.sourcePayload == null
        ? null
        : _dynamicMap(value.sourcePayload!),
  };
}

Map<String, dynamic> _runtimeHealthJson(core.RuntimeHealthResponse value) {
  return {
    'metricsEnabled': value.metricsEnabled,
    'state': value.state,
    'stateCode': value.stateCode,
    'sessionGeneration': value.sessionGeneration,
    'rawSubscriberDroppedTotal': value.rawSubscriberDroppedTotal,
    'metricsJson': value.metricsJson,
  };
}

Map<String, dynamic> _heartbeatIntervalJson(
  core.HeartbeatEffectiveIntervalResponse value,
) {
  return {
    'connected': value.connected,
    'intervalMs': value.intervalMs,
    'intervalSecs': value.intervalSecs,
  };
}

String _stringParam(
  Map<String, dynamic> source,
  String first, [
  String? second,
  String? third,
]) {
  for (final key in [first, second, third]) {
    if (key == null) continue;
    final value = source[key];
    if (value == null) continue;
    final text = value.toString().trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}

/// The `source: {kind, value}` media source of a build request.
core.MediaSource _mediaSourceParam(Map<String, dynamic> source) {
  final raw = source['source'];
  if (raw is! Map) throw ArgumentError('source is required');
  final kind = core.MediaSourceKind.values.firstWhere(
    (candidate) => candidate.name == raw['kind'],
    orElse: () => throw ArgumentError('source.kind is invalid'),
  );
  return core.MediaSource(kind: kind, value: '${raw['value'] ?? ''}'.trim());
}

String? _optionalStringParam(
  Map<String, dynamic> source,
  String first, [
  String? second,
  String? third,
]) {
  final value = _stringParam(source, first, second, third);
  return value.isEmpty ? null : value;
}

double _doubleParam(
  Map<String, dynamic> source,
  String first, [
  String? second,
  String? third,
]) {
  for (final key in [first, second, third]) {
    if (key == null) continue;
    final value = source[key];
    if (value is num) return value.toDouble();
    if (value is String) {
      final parsed = double.tryParse(value.trim());
      if (parsed != null) return parsed;
    }
  }
  return 0.0;
}

Map<String, Object?> _payloadData(Map<String, dynamic> source) {
  final raw = source['data'] ?? source['payload'];
  if (raw is Map) return _objectPayloadMap(raw);
  final data = <String, Object?>{};
  for (final entry in source.entries) {
    if (entry.key == 'op' || entry.key == 'conversationId') {
      continue;
    }
    data[entry.key] = entry.value as Object?;
  }
  return data;
}

/// 转发的源必须是**完整消息**，不是 id 存根。
///
/// 转发载荷要把原文嵌进去，核心侧 forward_item_from_source 会读
/// content / senderId / conversationId；早先按 { sourceMessageId } 传，
/// 反序列化成 IMMessage 时缺必填字段直接 INVALID_PARAMETER，转发每次都失败，
/// 契约因此改成了 Message。这里一度还在构造 ForwardSourceMessage，
/// 类型对不上，`flutter analyze` 直接报错。
///
/// 上游 provider 用 getRawMessageById 取的就是完整消息的原始 map，
/// 直接交给 SDK 的 messageFromJson 解析即可，不要再手工拼字段。
List<core.Message> _forwardSourceMessages(Object? raw) {
  if (raw is! List) return const [];
  final messages = <core.Message>[];
  for (final item in raw) {
    if (item is! Map) continue;
    messages.add(core.messageFromJson(item.cast<String, dynamic>()));
  }
  return messages;
}

core.MessageContent _messageContentFromBuildRequest(
  Map<String, dynamic> request,
) {
  final raw = request['content'];
  if (raw is Map) {
    final contentJson = _objectPayloadMap(raw);
    return core.MessageContent(
      contentType: _coreMessageContentType(contentJson['contentType']),
      data: _coreMessageContentData(contentJson),
    );
  }
  return core.MessageContent(
    contentType: _coreMessageContentType(request['contentType']),
    data: _payloadData(request),
  );
}

core.MessageContent _messageContentParam(
  Map<String, dynamic> request,
  String key,
) {
  final raw = request[key];
  if (raw is! Map) {
    throw ArgumentError.value(raw, key, 'expected SDK MessageContent map');
  }
  final contentJson = _objectPayloadMap(raw);
  return core.MessageContent(
    contentType: _coreMessageContentType(contentJson['contentType']),
    data: _coreMessageContentData(contentJson),
  );
}

/// The sender's name on a message JSON: its projected `sender` when that is a
/// name, else the snapshot name, else an unnamed person (an id is never a
/// name).
core.DisplayName _senderOf(Map<String, Object?> json) {
  final sender = json['sender'];
  if (sender is Map && sender['kind'] == 'named' && sender['text'] is String) {
    return core.DisplayName(
      kind: core.DisplayNameKind.named,
      text: sender['text'] as String,
    );
  }
  final name = '${json['senderDisplayName'] ?? ''}'.trim().isNotEmpty
      ? '${json['senderDisplayName']}'.trim()
      : '${json['senderName'] ?? ''}'.trim();
  if (name.isNotEmpty) {
    return core.DisplayName(kind: core.DisplayNameKind.named, text: name);
  }
  final id = '${json['senderId'] ?? ''}'.trim();
  return core.DisplayName(
    kind: core.DisplayNameKind.unnamed,
    entity: core.NameEntity.person,
    idTail: id.length <= 4 ? id : id.substring(id.length - 4),
  );
}

core.Message _coreMessageFromSdkJson(Map<String, Object?> json) {
  final clientMsgId = json['clientMsgId']?.toString().trim() ?? '';
  final conversationId = json['conversationId']?.toString().trim() ?? '';
  if (clientMsgId.isEmpty || conversationId.isEmpty) {
    throw ArgumentError.value(
      json,
      'messageJson',
      'expected camelCase SDK message JSON with clientMsgId and conversationId',
    );
  }

  final rawContent = json['content'];
  core.MessageContent? content;
  if (rawContent is Map) {
    final contentJson = _objectPayloadMap(rawContent);
    content = core.MessageContent(
      contentType: _coreMessageContentType(contentJson['contentType']),
      data: _coreMessageContentData(contentJson),
    );
  }
  return core.Message(
    serverId: json['serverId']?.toString() ?? '',
    clientMsgId: clientMsgId,
    conversationId: conversationId,
    conversationType: _intValue(json['conversationType']),
    channelId: json['channelId']?.toString() ?? '',
    senderId: json['senderId']?.toString() ?? '',
    source: _intValue(json['source']),
    conversationSeq: _intValue(json['conversationSeq']),
    createdAt: _intValue(json['createdAt']),
    clientCreatedAt: _intValue(json['clientCreatedAt']),
    messageType: _intValue(json['messageType']),
    content: content,
    sender: _senderOf(json),
    senderName: json['senderName']?.toString() ?? '',
    senderAvatar: json['senderAvatar']?.toString() ?? '',
    senderDisplayName: json['senderDisplayName']?.toString() ?? '',
    replyTo: json['replyTo']?.toString(),
    quotePreview: json['quotePreview']?.toString(),
    status: _intValue(json['status']),
    isRead: _boolValue(json['isRead']),
    isRecalled: _boolValue(json['isRecalled']),
    isEdited: _boolValue(json['isEdited']),
    mentionUsers: _stringList(json['mentionUsers']),
    mentionAll: _boolValue(json['mentionAll']),
    attributes: _stringMap(json['attributes']),
    extensions: _bytesMap(json['extensions']),
    reactions: _reactionList(json['reactions']),
    version: _intValue(json['version']),
    updatedAt: _intValue(json['updatedAt']),
    localState: _localStateFromJson(json['localState']),
    timelineKey: _requiredStringField(json, 'timelineKey', 'Message'),
    timelineSortTs: _requiredIntField(json, 'timelineSortTs', 'Message'),
  );
}

core.MessageContentType _coreMessageContentType(Object? value) {
  if (value is num) {
    final index = value.toInt().clamp(
      0,
      core.MessageContentType.values.length - 1,
    );
    return core.MessageContentType.values[index];
  }
  final normalized = value
      ?.toString()
      .replaceAll('-', '_')
      .trim()
      .toLowerCase();
  if (normalized == null || normalized.isEmpty) {
    return core.MessageContentType.custom;
  }
  for (final type in core.MessageContentType.values) {
    if (_snakeCase(type.name) == normalized) {
      return type;
    }
  }
  return core.MessageContentType.custom;
}

Map<String, Object?> _coreMessageContentData(Map<String, Object?> contentJson) {
  final data = contentJson['data'];
  if (data is Map && data.isNotEmpty) {
    return _objectPayloadMap(data);
  }
  final out = <String, Object?>{};
  for (final entry in contentJson.entries) {
    switch (entry.key) {
      case 'contentType':
      case 'messageType':
      case 'data':
        break;
      default:
        out[entry.key] = entry.value;
    }
  }
  return out;
}

Map<String, Object?> _objectPayloadMap(Map source) {
  return source.map<String, Object?>(
    (key, value) => MapEntry(key.toString(), _dynamicValue(value)),
  );
}

int _intValue(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? 0;
  return 0;
}

String _requiredStringField(
  Map<String, Object?> json,
  String key,
  String context,
) {
  final text = json[key]?.toString();
  if (text == null || text.trim().isEmpty) {
    throw ArgumentError.value(json, context, '$context.$key is required');
  }
  return text;
}

int _requiredIntField(Map<String, Object?> json, String key, String context) {
  final value = json[key];
  if (value == null || (value is String && value.trim().isEmpty)) {
    throw ArgumentError.value(json, context, '$context.$key is required');
  }
  if (value is num) return value.toInt();
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw ArgumentError.value(json, context, '$context.$key must be an integer');
}

int? _optionalInt(Object? value) {
  if (value == null) return null;
  return _intValue(value);
}

bool _boolValue(Object? value) => value == true;

List<String> _stringList(Object? value) {
  if (value is! List) return const [];
  return value.map((item) => item.toString()).toList(growable: false);
}

Map<String, String> _stringMap(Object? value) {
  if (value is! Map) return const {};
  return value.map((key, entry) => MapEntry(key.toString(), entry.toString()));
}

Map<String, String>? _optionalStringMap(Object? value) {
  final map = _stringMap(value);
  return map.isEmpty ? null : map;
}

Map<String, List<int>> _bytesMap(Object? value) {
  if (value is! Map) return const {};
  final out = <String, List<int>>{};
  for (final entry in value.entries) {
    final raw = entry.value;
    if (raw is List) {
      out[entry.key.toString()] = raw
          .whereType<num>()
          .map((item) => item.toInt())
          .toList(growable: false);
    }
  }
  return out;
}

List<core.ReactionEntry> _reactionList(Object? value) {
  if (value is! List) return const [];
  return value
      .whereType<Map>()
      .map((item) {
        final json = _objectPayloadMap(item);
        return core.ReactionEntry(
          emoji: json['emoji']?.toString() ?? '',
          userIds: _stringList(json['userIds']),
          count: _intValue(json['count']),
        );
      })
      .toList(growable: false);
}

core.MessageLocalState? _localStateFromJson(Object? value) {
  if (value is! Map) return null;
  final json = _objectPayloadMap(value);
  return core.MessageLocalState(
    sending: _boolValue(json['sending']),
    failed: _boolValue(json['failed']),
    isLocal: _boolValue(json['isLocal']),
    sortTs: _intValue(json['sortTs']),
  );
}

String _snakeCase(String value) {
  final buffer = StringBuffer();
  for (var i = 0; i < value.length; i++) {
    final char = value[i];
    final lower = char.toLowerCase();
    if (i > 0 && char != lower) buffer.write('_');
    buffer.write(lower);
  }
  return buffer.toString();
}

String _safeSdkJsonForLog(Object? value) {
  try {
    return jsonEncode(value);
  } catch (_) {
    return value.toString();
  }
}

final class _CoreMessageSendCallback extends core.MessageSendCallback {
  _CoreMessageSendCallback({
    void Function(Map<String, dynamic> progress)? onProgress,
    void Function(Map<String, dynamic> ack)? onSuccess,
    void Function(Map<String, dynamic> failure)? onFailure,
  }) : _onProgress = onProgress,
       _onSuccess = onSuccess,
       _onFailure = onFailure;

  final void Function(Map<String, dynamic> progress)? _onProgress;
  final void Function(Map<String, dynamic> ack)? _onSuccess;
  final void Function(Map<String, dynamic> failure)? _onFailure;

  Map<String, dynamic>? lastProgress;
  Map<String, dynamic>? lastAck;
  Map<String, dynamic>? lastFailure;

  @override
  void onProgress(core.ProgressEvent event) {
    lastProgress = SdkModelMapper.progressJsonFromCore(event);
    _onProgress?.call(lastProgress!);
  }

  @override
  void onSuccess(core.MessageSendAckEvent event) {
    lastAck = {
      'success': true,
      ...SdkModelMapper.sendAckJsonFromCore(event.ack),
      'progress': lastProgress,
    };
    _onSuccess?.call(lastAck!);
  }

  @override
  void onFailure(core.MessageSendFailedEvent event) {
    lastFailure = {
      'success': false,
      'clientMsgId': event.clientMsgId,
      'reason': event.reason,
      'error': SdkModelMapper.errorJsonFromCore(event.error),
      'progress': lastProgress,
    };
    _onFailure?.call(lastFailure!);
  }
}

Map<String, dynamic> _dynamicMap(Map source) {
  return source.map(
    (key, value) => MapEntry(key.toString(), _dynamicValue(value)),
  );
}

Object? _dynamicValue(Object? value) {
  if (value is Map) return _dynamicMap(value);
  if (value is List) return value.map(_dynamicValue).toList(growable: false);
  return value;
}
