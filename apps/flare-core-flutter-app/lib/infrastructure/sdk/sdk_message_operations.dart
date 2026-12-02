part of 'flare_core_sdk_wrapper.dart';

mixin _SdkMessageOperations {
  core.FlareImClient get _client;

  Future<core.Message> createTextMessage({
    required String conversationId,
    required String text,
  }) async {
    return _client.messageBuilder.buildText(
      core.BuildTextMessageRequest(conversationId: conversationId, text: text),
    );
  }

  Future<core.Message> messageBuild(Map<String, dynamic> request) {
    return _buildMessageFromJson(request);
  }

  Future<Map<String, dynamic>> messageBuildJson(
    Map<String, dynamic> request,
  ) async {
    final message = await messageBuild(request);
    return SdkModelMapper.messageJsonFromCore(message);
  }

  Future<Map<String, dynamic>> normalizeRichDocFromMarkdown(
    String markdown,
  ) async {
    final normalized = await _client.messageBuilder
        .normalizeRichDocFromMarkdown(
          core.NormalizeRichDocFromMarkdownRequest(markdown: markdown),
        );
    return _richDocNormalizedJson(normalized);
  }

  Future<Map<String, dynamic>> normalizeRichDocFromHtml(String html) async {
    final normalized = await _client.messageBuilder.normalizeRichDocFromHtml(
      core.NormalizeRichDocFromHtmlRequest(html: html),
    );
    return _richDocNormalizedJson(normalized);
  }

  Future<Map<String, dynamic>> normalizeRichDocFromDocJson(
    String docJson,
  ) async {
    final normalized = await _client.messageBuilder.normalizeRichDocFromDocJson(
      core.NormalizeRichDocFromDocJsonRequest(docJson: docJson),
    );
    return _richDocNormalizedJson(normalized);
  }

  Future<Map<String, dynamic>> messageDispatchJson(
    String op,
    Map<String, dynamic> params,
  ) async {
    if (op == 'typing') {
      final request = _objectMap(params);
      await _client.messages.setTyping({
        'conversationId': request['conversationId'],
        'isTyping': request['isTyping'],
      });
      return {'success': true};
    }
    return _dynamicMap(
      await _client.messages.dispatchMessage({'op': op, ..._objectMap(params)}),
    );
  }

  Future<Map<String, dynamic>> messageCommandJson(
    String op,
    Map<String, dynamic> params,
  ) async {
    final request = _objectMap(params);
    switch (op) {
      case 'edit_text_by_message_id':
        await _client.messages.editTextByMessageId(request);
      case 'delete_for_self':
        await _client.messages.deleteMessageForSelf(request);
      case 'delete_for_everyone':
        await _client.messages.deleteMessageForEveryone(request);
      case 'mark_read_and_burn':
        await _client.messages.markMessageReadAndBurn(request);
      case 'add_reaction':
        await _client.messages.addReaction(request);
      case 'remove_reaction':
        await _client.messages.removeReaction(request);
      case 'pin':
        await _client.messages.pinMessage(request);
      case 'unpin':
        await _client.messages.unpinMessage(request);
      case 'pin_by_message_id':
        await _client.messages.pinMessageById(request);
      case 'unpin_by_message_id':
        await _client.messages.unpinMessageById(request);
      case 'mark':
        await _client.messages.markMessage(request);
      case 'mark_with_color':
        await _client.messages.markMessageWithColor(request);
      case 'unmark':
        await _client.messages.unmarkMessage(request);
      case 'mark_by_message_id':
        await _client.messages.markMessageById(request);
      case 'unmark_by_message_id':
        await _client.messages.unmarkMessageById(request);
      case 'edit_rich_doc_by_message_id':
        await _client.messages.editRichDocByMessageId(request);
      default:
        return messageDispatchJson(op, params);
    }
    return {'success': true, 'op': op};
  }

  Future<Map<String, dynamic>> getMessageJson(
    Map<String, dynamic> request,
  ) async {
    final message = await getMessage(request);
    return message == null ? {} : SdkModelMapper.messageJsonFromCore(message);
  }

  Future<core.Message?> getMessage(Map<String, dynamic> request) async {
    final result = await _client.messages.getMessage(_objectMap(request));
    return result.message;
  }

  Future<Map<String, dynamic>> getRawMessageJson(
    Map<String, dynamic> request,
  ) async {
    final result = await _client.messages.getRawMessage(_objectMap(request));
    final message = result.message;
    return message == null ? {} : SdkModelMapper.messageJsonFromCore(message);
  }

  Future<Map<String, dynamic>> sendMessageNoOss(
    Map<String, dynamic> buildRequest,
  ) async {
    final message = await _buildMessageFromJson(buildRequest);
    final response = await _client.messages.sendMessageNoOss(
      core.SendMessageRequest(message: message),
    );
    return {
      'success': true,
      ...SdkModelMapper.sendAckJsonFromCore(response),
      'message': SdkModelMapper.messageJsonFromCore(message),
    };
  }

  Future<Map<String, dynamic>> sendCoreMessage(
    core.Message message, {
    void Function(Map<String, dynamic> progress)? onProgress,
    void Function(Map<String, dynamic> ack)? onSuccess,
    void Function(Map<String, dynamic> failure)? onFailure,
  }) async {
    final clientMsgId = message.clientMsgId;
    final conversationId = message.conversationId;
    final callback = _CoreMessageSendCallback(
      onProgress: onProgress,
      onSuccess: onSuccess,
      onFailure: onFailure,
    );
    try {
      final response = await _client.messages.sendMessage(
        core.SendMessageRequest(message: message),
        callback,
      );
      final ack = SdkModelMapper.sendAckJsonFromCore(response);
      return {
        'success': true,
        if (callback.lastAck != null) ...callback.lastAck!,
        ...ack,
        if (callback.lastProgress != null) 'progress': callback.lastProgress,
      };
    } catch (error, stackTrace) {
      final failure = callback.lastFailure;
      debugPrintSynchronously(
        '[flare-im] sdk.message.send native failure '
        'conversationId=$conversationId '
        'clientMsgId=$clientMsgId '
        'error=$error '
        'failure=${_safeSdkJsonForLog(failure)}',
      );
      if (failure != null) return failure;
      debugPrintSynchronously(
        '[flare-im] sdk.message.send exception stack '
        'conversationId=$conversationId '
        'clientMsgId=$clientMsgId\n$stackTrace',
      );
      rethrow;
    }
  }

  Future<Map<String, dynamic>> sendMessage(
    String messageJson, {
    void Function(Map<String, dynamic> progress)? onProgress,
    void Function(Map<String, dynamic> ack)? onSuccess,
    void Function(Map<String, dynamic> failure)? onFailure,
  }) async {
    final decoded = jsonDecode(messageJson);
    if (decoded is! Map) {
      throw ArgumentError.value(
        messageJson,
        'messageJson',
        'expected JSON object',
      );
    }
    final request = decoded.map<String, Object?>(
      (key, value) => MapEntry(key.toString(), value as Object?),
    );
    final message = _coreMessageFromSdkJson(request);
    return sendCoreMessage(
      message,
      onProgress: onProgress,
      onSuccess: onSuccess,
      onFailure: onFailure,
    );
  }

  Future<void> messageRecall(String conversationId, String messageId) {
    return _client.messages.recallMessage({
      'conversationId': conversationId,
      'messageId': messageId,
    });
  }

  Future<void> messageDelete(String conversationId, String messageId) {
    return _client.messages.deleteMessage({
      'conversationId': conversationId,
      'messageId': messageId,
    });
  }

  Future<List<core.Message>> searchMessages({
    required String keyword,
    String? conversationId,
    required List<core.MessageSearchKind> kinds,
    int limit = 50,
  }) async {
    final query = core.MessageSearchQuery(
      keyword: keyword.trim(),
      conversationId: conversationId?.trim().isEmpty == true
          ? null
          : conversationId?.trim(),
      kinds: kinds,
      limit: limit,
    );
    final response = await _client.messages.searchMessagesByQuery(query);
    return response.messages;
  }

  Map<String, Object?> _objectMap(Map<String, dynamic> source) {
    return source.map((key, value) => MapEntry(key, value as Object?));
  }

  Future<core.Message> _buildMessageFromJson(Map<String, dynamic> request) {
    final op = _stringParam(request, 'op').trim();
    final conversationId = _stringParam(request, 'conversationId');
    final builder = _client.messageBuilder;
    switch (op) {
      case 'create_text':
      case 'buildText':
        return builder.buildText(
          core.BuildTextMessageRequest(
            conversationId: conversationId,
            text: _stringParam(request, 'text', 'body'),
          ),
        );
      case 'create_quote':
        return builder.buildQuote(
          core.BuildQuoteMessageRequest(
            conversationId: conversationId,
            quotedMessageId: _stringParam(request, 'quotedMessageId'),
            text: _stringParam(request, 'text'),
            quotedSenderId: _optionalStringParam(request, 'quotedSenderId'),
            quotedTextPreview: _optionalStringParam(
              request,
              'quotedTextPreview',
            ),
            quotedContent: _messageContentParam(request, 'quotedContent'),
          ),
        );
      case 'create_thread_reply':
        return builder.buildThreadReply(
          core.BuildThreadReplyMessageRequest(
            conversationId: conversationId,
            threadId: _stringParam(request, 'threadId'),
            text: _stringParam(request, 'text'),
          ),
        );
      case 'create_forward':
        return builder.buildForward(
          core.BuildForwardMessageRequest(
            conversationId: conversationId,
            merge: _boolValue(request['merge']),
            title: _stringParam(request, 'title'),
            sourceMessages: _forwardSourceMessages(request['sourceMessages']),
          ),
        );
      case 'create_image':
        return builder.buildImage(
          core.BuildImageMessageRequest(
            conversationId: conversationId,
            imageId: _stringParam(request, 'imageId', 'fileId'),
          ),
        );
      case 'create_video':
        return builder.buildVideo(
          core.BuildVideoMessageRequest(
            conversationId: conversationId,
            videoId: _stringParam(request, 'videoId', 'fileId'),
          ),
        );
      case 'create_audio':
        return builder.buildAudio(
          core.BuildAudioMessageRequest(
            conversationId: conversationId,
            audioId: _stringParam(request, 'audioId', 'fileId'),
          ),
        );
      case 'create_file':
        return builder.buildFile(
          core.BuildFileMessageRequest(
            conversationId: conversationId,
            fileId: _stringParam(request, 'fileId'),
          ),
        );
      case 'create_emoji':
        return builder.buildEmoji(
          core.BuildEmojiMessageRequest(
            conversationId: conversationId,
            emoji: _stringParam(request, 'emoji', 'text'),
          ),
        );
      case 'create_location':
        return builder.buildLocation(
          core.BuildLocationMessageRequest(
            conversationId: conversationId,
            latitude: _doubleParam(request, 'latitude', 'lat'),
            longitude: _doubleParam(request, 'longitude', 'lng', 'lon'),
            title: _optionalStringParam(request, 'title'),
            address: _optionalStringParam(request, 'address'),
          ),
        );
      case 'create_sticker':
        return builder.buildSticker(
          core.BuildStickerMessageRequest(
            conversationId: conversationId,
            stickerId: _stringParam(request, 'stickerId'),
            packageId: _optionalStringParam(request, 'packageId'),
            payload: core.StickerContentPayload(
              stickerId: _stringParam(request, 'stickerId'),
              packageId: _optionalStringParam(request, 'packageId'),
              url: _optionalStringParam(request, 'url'),
              width: _optionalInt(request['width']),
              height: _optionalInt(request['height']),
              format: _optionalStringParam(request, 'format'),
            ),
          ),
        );
      case 'create_link_card':
        return builder.buildLinkCard(
          core.BuildLinkCardMessageRequest(
            conversationId: conversationId,
            url: _stringParam(request, 'url'),
            title: _optionalStringParam(request, 'title'),
            description: _optionalStringParam(request, 'description'),
          ),
        );
      case 'create_card':
        return builder.buildCard(
          core.BuildCardMessageRequest(
            conversationId: conversationId,
            id: _stringParam(request, 'id'),
            cardType: _optionalStringParam(request, 'cardType'),
            title: _optionalStringParam(request, 'title'),
            subtitle: _optionalStringParam(request, 'subtitle'),
            avatar: _optionalStringParam(request, 'avatar'),
          ),
        );
      case 'create_rich_doc':
        return builder.buildRichDoc(
          core.BuildRichDocMessageRequest(
            conversationId: conversationId,
            docJson: _stringParam(request, 'docJson'),
            contentSchema:
                _stringParam(request, 'contentSchema', 'schema').isEmpty
                ? 'rich_doc'
                : _stringParam(request, 'contentSchema', 'schema'),
            plainText: _stringParam(
              request,
              'plainText',
              'searchText',
              'title',
            ),
            inputFormat: _optionalStringParam(request, 'inputFormat'),
            inputFormatVersion: _optionalInt(request['inputFormatVersion']),
            sourcePayload: _optionalStringMap(request['sourcePayload']),
            title: _optionalStringParam(request, 'title'),
            searchText: _optionalStringParam(request, 'searchText'),
            renderHintsJson: _optionalStringParam(request, 'renderHintsJson'),
          ),
        );
      case 'create_system':
        return builder.buildSystem(
          core.BuildSystemMessageRequest(
            conversationId: conversationId,
            eventKind: _stringParam(request, 'eventKind', 'kind', 'type'),
            body: _stringParam(request, 'body', 'text'),
          ),
        );
      case 'create_notification':
        return builder.buildNotification(
          core.BuildNotificationMessageRequest(
            conversationId: conversationId,
            title: _stringParam(request, 'title'),
            body: _stringParam(request, 'body', 'text'),
          ),
        );
      case 'create_custom':
        return builder.buildCustom(
          core.BuildCustomMessageRequest(
            conversationId: conversationId,
            type: _stringParam(request, 'type', 'typeKey'),
          ),
        );
      case 'create_placeholder':
        return builder.buildPlaceholder(
          core.BuildPlaceholderMessageRequest(
            conversationId: conversationId,
            reason: _stringParam(request, 'reason', 'hint', 'text'),
          ),
        );
      case 'create_image_group':
        return builder.buildImageGroup(
          core.BuildImageGroupMessageRequest(
            conversationId: conversationId,
            payload: core.ImageGroupContentPayload(
              images: const [],
              title: _optionalStringParam(request, 'title'),
            ),
          ),
        );
      case 'create_with_content':
      case 'buildWithContent':
        return builder.buildWithContent(
          core.BuildWithContentMessageRequest(
            conversationId: conversationId,
            content: _messageContentFromBuildRequest(request),
          ),
        );
      default:
        return builder.buildWithContent(
          core.BuildWithContentMessageRequest(
            conversationId: conversationId,
            content: _messageContentFromBuildRequest(request),
          ),
        );
    }
  }
}
