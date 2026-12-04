part of 'sdk_lab_provider.dart';

/// A build request's media: the id of a file already uploaded, filled in by hand in the lab.
const _uploadedSource = <String, Object?>{'kind': 'uploaded', 'value': ''};

String sdkLabDefaultBuilderPayloadJson(Map<String, Object?> entry) {
  return const JsonEncoder.withIndent(
    '  ',
  ).convert(sdkLabDefaultBuilderPayload(entry));
}

Map<String, Object?> sdkLabDefaultBuilderPayload(Map<String, Object?> entry) {
  final contentType = '${entry['contentType'] ?? ''}';
  final op = _wireBuildOp('${entry['op'] ?? ''}');
  final payload = <String, Object?>{'op': op, 'conversationId': ''};
  switch (contentType) {
    case 'text':
      payload['text'] = 'Hello from Flutter SDK Lab';
    case 'image':
      payload['source'] = _uploadedSource;
    case 'imageGroup':
      payload['imageIds'] = <String>[];
    case 'video':
      payload['source'] = _uploadedSource;
    case 'audio':
      payload
        ..['source'] = _uploadedSource
        ..['durationMs'] = 0;
    case 'file':
      payload
        ..['source'] = _uploadedSource
        ..['name'] = 'flare-sdk-lab.bin'
        ..['size'] = 0;
    case 'location':
      payload
        ..['latitude'] = 0
        ..['longitude'] = 0
        ..['name'] = 'SDK Lab'
        ..['address'] = '';
    case 'card':
      payload['card'] = <String, Object?>{
        'title': 'SDK Lab Card',
        'subtitle': '',
        'url': '',
      };
    case 'sticker':
      payload['stickerId'] = '';
    case 'emoji':
      payload['emoji'] = '👍';
    case 'quote':
      payload
        ..['text'] = 'Quoted reply from SDK Lab'
        ..['quotedMessageId'] = '';
    case 'linkCard':
      payload
        ..['url'] = 'https://flare.im'
        ..['title'] = 'Flare IM'
        ..['description'] = '';
    case 'forward':
      payload['messageIds'] = <String>[];
    case 'thread':
      payload
        ..['rootMessageId'] = ''
        ..['text'] = 'Thread reply from SDK Lab';
    case 'miniProgram':
      payload['miniProgram'] = <String, Object?>{
        'appId': '',
        'path': '',
        'title': 'SDK Lab Mini Program',
      };
    case 'richText':
      payload['docJson'] = '{"type":"doc","content":[]}';
    case 'system':
    case 'notification':
    case 'custom':
      payload
        ..['contentType'] = 'custom'
        ..['data'] = <String, Object?>{'source': 'flutter_sdk_lab'};
    case 'placeholder':
      payload['reason'] = 'SDK Lab placeholder';
    default:
      payload['data'] = <String, Object?>{'source': 'flutter_sdk_lab'};
  }
  return payload;
}

String _wireBuildOp(String opName) {
  if (opName.isEmpty) return 'create_text';
  final buffer = StringBuffer();
  for (var i = 0; i < opName.length; i += 1) {
    final char = opName[i];
    final lower = char.toLowerCase();
    if (i > 0 && char != lower) buffer.write('_');
    buffer.write(lower);
  }
  return buffer.toString();
}
