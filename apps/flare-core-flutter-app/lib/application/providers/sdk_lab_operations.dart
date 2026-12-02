part of 'sdk_lab_provider.dart';

final class SdkLabOperationTemplate {
  const SdkLabOperationTemplate({
    required this.id,
    required this.family,
    required this.title,
    required this.description,
    required this.defaultPayload,
  });

  final String id;
  final String family;
  final String title;
  final String description;
  final Map<String, Object?> defaultPayload;

  String get defaultJson {
    return const JsonEncoder.withIndent('  ').convert(defaultPayload);
  }
}

const sdkLabOperationTemplates = <SdkLabOperationTemplate>[
  SdkLabOperationTemplate(
    id: 'conversation.bootstrap_home',
    family: 'Conversation',
    title: 'Bootstrap Home Timeline',
    description:
        'Core-owned home snapshot for conversation list bootstrapping.',
    defaultPayload: {'conversationLimit': 50},
  ),
  SdkLabOperationTemplate(
    id: 'conversation.open_timeline',
    family: 'Conversation',
    title: 'Open Conversation Timeline',
    description: 'Core-owned first page when entering a conversation.',
    defaultPayload: {'conversationId': '', 'messageLimit': 30},
  ),
  SdkLabOperationTemplate(
    id: 'conversation.get_or_create_group_by_user_ids',
    family: 'Conversation',
    title: 'Get Group By User Ids',
    description: 'Create or hydrate a group conversation from participant ids.',
    defaultPayload: {
      'userIds': ['{{currentUserId}}'],
      'displayName': 'SDK Lab Group',
    },
  ),
  SdkLabOperationTemplate(
    id: 'conversation.get_multiple',
    family: 'Conversation',
    title: 'Get Multiple Conversations',
    description: 'Bulk hydrate known conversation ids.',
    defaultPayload: {'conversationIds': <String>[]},
  ),
  SdkLabOperationTemplate(
    id: 'message.build_raw',
    family: 'Message',
    title: 'Build Typed Message',
    description:
        'Exercise typed messageBuilder operations with editable payload.',
    defaultPayload: {
      'op': 'create_text',
      'conversationId': '',
      'text': 'Hello from Flutter SDK Lab',
    },
  ),
  SdkLabOperationTemplate(
    id: 'message.send_no_oss',
    family: 'Message',
    title: 'Send Message No OSS',
    description: 'Build a message then send through messages.sendMessageNoOss.',
    defaultPayload: {
      'op': 'create_text',
      'conversationId': '',
      'text': 'No OSS path from Flutter SDK Lab',
    },
  ),
  SdkLabOperationTemplate(
    id: 'message.get',
    family: 'Message',
    title: 'Get Message',
    description: 'Fetch and decode one message through messages.getMessage.',
    defaultPayload: {'messageId': ''},
  ),
  SdkLabOperationTemplate(
    id: 'message.get_raw',
    family: 'Message',
    title: 'Get Raw Message',
    description: 'Fetch one message without app-side entity mapping.',
    defaultPayload: {'messageId': ''},
  ),
  SdkLabOperationTemplate(
    id: 'message.mark_read_and_burn',
    family: 'Message',
    title: 'Mark Read And Burn',
    description: 'Typed read-and-burn mutation for ephemeral messages.',
    defaultPayload: {'messageId': ''},
  ),
  SdkLabOperationTemplate(
    id: 'message.edit_rich_doc_by_message_id',
    family: 'Message',
    title: 'Edit Rich Doc By Message Id',
    description: 'Apply a RichDoc v2 payload to an existing rich-doc message.',
    defaultPayload: {'messageId': '', 'docJson': '{"type":"doc","content":[]}'},
  ),
  SdkLabOperationTemplate(
    id: 'message.pin',
    family: 'Message',
    title: 'Pin Message Object',
    description: 'Typed object-based pin path; paste a message payload.',
    defaultPayload: {'message': <String, Object?>{}},
  ),
  SdkLabOperationTemplate(
    id: 'message.unpin',
    family: 'Message',
    title: 'Unpin Message Object',
    description: 'Typed object-based unpin path; paste a message payload.',
    defaultPayload: {'message': <String, Object?>{}},
  ),
  SdkLabOperationTemplate(
    id: 'message.mark_with_color',
    family: 'Message',
    title: 'Mark Message With Color',
    description: 'Typed colored mark command.',
    defaultPayload: {'messageId': '', 'color': 'yellow'},
  ),
  SdkLabOperationTemplate(
    id: 'message.unmark_by_message_id',
    family: 'Message',
    title: 'Unmark Message By Id',
    description: 'Typed unmark command by message id.',
    defaultPayload: {'messageId': ''},
  ),
  SdkLabOperationTemplate(
    id: 'rich_doc.normalize_markdown',
    family: 'Message Builder',
    title: 'Normalize RichDoc Markdown',
    description: 'Core RichDoc v2 normalization from Markdown.',
    defaultPayload: {'markdown': '# Flare\\n\\nHello from SDK Lab.'},
  ),
  SdkLabOperationTemplate(
    id: 'rich_doc.normalize_html',
    family: 'Message Builder',
    title: 'Normalize RichDoc HTML',
    description: 'Core RichDoc v2 normalization from HTML.',
    defaultPayload: {'html': '<h1>Flare</h1><p>Hello from SDK Lab.</p>'},
  ),
  SdkLabOperationTemplate(
    id: 'rich_doc.normalize_doc_json',
    family: 'Message Builder',
    title: 'Normalize RichDoc JSON',
    description: 'Core RichDoc v2 validation from editor JSON.',
    defaultPayload: {'docJson': '{"type":"doc","content":[]}'},
  ),
  SdkLabOperationTemplate(
    id: 'media.get_url',
    family: 'Media',
    title: 'Get Media URL',
    description: 'Resolve a stable media access URL.',
    defaultPayload: {'mediaId': '', 'expiresIn': 3600},
  ),
  SdkLabOperationTemplate(
    id: 'media.temp_download_url',
    family: 'Media',
    title: 'Get Temp Download URL',
    description: 'Resolve a temporary download URL for a file id.',
    defaultPayload: {'fileId': '', 'expiresIn': 3600},
  ),
  SdkLabOperationTemplate(
    id: 'media.resolve_access',
    family: 'Media',
    title: 'Resolve Media Access',
    description: 'Resolve download/access metadata for a file id.',
    defaultPayload: {'fileId': '', 'expiresIn': 3600},
  ),
  SdkLabOperationTemplate(
    id: 'media.cache_remote',
    family: 'Media',
    title: 'Cache Remote Media',
    description: 'Ask core media cache to cache a remote file.',
    defaultPayload: {'fileId': '', 'expiresIn': 3600},
  ),
  SdkLabOperationTemplate(
    id: 'media.user_download_get_saved_path',
    family: 'Media',
    title: 'Get User Download Saved Path',
    description: 'Lookup a saved download path by download key.',
    defaultPayload: {'downloadKey': ''},
  ),
  SdkLabOperationTemplate(
    id: 'media.user_download_delete_record',
    family: 'Media',
    title: 'Delete User Download Record',
    description: 'Delete one local user-download record.',
    defaultPayload: {'downloadKey': ''},
  ),
  SdkLabOperationTemplate(
    id: 'media.cancel_user_file_download',
    family: 'Media',
    title: 'Cancel User File Download',
    description: 'Cancel an in-flight user download by key.',
    defaultPayload: {'downloadKey': ''},
  ),
  SdkLabOperationTemplate(
    id: 'media.download_file_to_downloads',
    family: 'Media',
    title: 'Download File To Downloads',
    description: 'Download or copy a source into the user downloads area.',
    defaultPayload: {
      'downloadKey': 'sdk-lab-download',
      'displayFileName': 'flare-sdk-lab.bin',
      'sourcePath': null,
      'sourceUrl': null,
      'remoteFileId': null,
      'expiresIn': 3600,
    },
  ),
  SdkLabOperationTemplate(
    id: 'presence.batch_get',
    family: 'Presence',
    title: 'Batch Get Presence',
    description: 'Batch presence query with editable user ids.',
    defaultPayload: {
      'userIds': ['{{currentUserId}}'],
    },
  ),
  SdkLabOperationTemplate(
    id: 'capability.dispatch',
    family: 'Capability',
    title: 'Dispatch Capability',
    description: 'Generic optional capability dispatch.',
    defaultPayload: {
      'capability': 'call',
      'op': 'probe',
      'userId': '{{currentUserId}}',
    },
  ),
  SdkLabOperationTemplate(
    id: 'connection.get_status',
    family: 'Connection',
    title: 'Connection Status',
    description:
        'Read connection://status: phase, access point, protocol, retry.',
    defaultPayload: <String, Object?>{},
  ),
  SdkLabOperationTemplate(
    id: 'connection.reconnect_now',
    family: 'Connection',
    title: 'Reconnect Now',
    description: 'Reset the backoff and start a connection round at once.',
    defaultPayload: <String, Object?>{},
  ),
  SdkLabOperationTemplate(
    id: 'diagnostics.runtime_health',
    family: 'Diagnostics',
    title: 'Runtime Health',
    description:
        'Read runtime metrics, state, and bounded event drop counters.',
    defaultPayload: <String, Object?>{},
  ),
  SdkLabOperationTemplate(
    id: 'sdk.heartbeat_effective_interval',
    family: 'Session',
    title: 'Heartbeat Effective Interval',
    description: 'Read the currently effective adaptive heartbeat interval.',
    defaultPayload: <String, Object?>{},
  ),
  SdkLabOperationTemplate(
    id: 'sdk.set_heartbeat_nat_timeout',
    family: 'Session',
    title: 'Set Heartbeat NAT Timeout',
    description: 'Provide or clear the observed NAT idle timeout hint.',
    defaultPayload: {'natTimeoutSecs': 60},
  ),
  SdkLabOperationTemplate(
    id: 'sdk.current_user_id',
    family: 'Session',
    title: 'Current User Id',
    description: 'Read the active SDK user identity.',
    defaultPayload: <String, Object?>{},
  ),
  SdkLabOperationTemplate(
    id: 'sdk.session_active',
    family: 'Session',
    title: 'Session Active',
    description: 'Read session and connection booleans through diagnostics.',
    defaultPayload: <String, Object?>{},
  ),
];
