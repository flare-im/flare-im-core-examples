import { translateFlare } from "@flare-im/vue-ui/i18n";
import type {
  AudioContentPayload,FileContentPayload,
  FlareImClient,
  ImageGroupContentPayload,
  ImageContentPayload,
  Message,MessageSendCallback,
  MessageSearchKind, SendMessageResponse, VideoContentPayload
} from "@flare-im/sdk/web";
import {
  FlareSdkException,
  MessageBuildOp,
  MessageSendStage,
} from "@flare-im/sdk/web";

import {
  type BuildAndSendMessageRequest,
  SEND_PENDING_SAFETY_MS,
  contentTypeParam,
  mediaSourceListParam,
  mediaSourceParam,
  messageContentParam,
  optionalRecordParam,
  optionalStringParam,
  recordParam,
  requiredNumberParam,
  requiredStringParam,
  stringListParam,
} from "./coreClientSupport";

export function createCoreMessageGateway(client: FlareImClient) {
  function sendMessageUntilSettled(
    message: Message,
    callback?: MessageSendCallback,
  ): Promise<void> {
    return new Promise((resolve, reject) => {
      let settled = false;

      function finish(): boolean {
        if (settled) return false;
        settled = true;
        clearTimeout(timeout);
        subscription.unsubscribe();
        return true;
      }

      function fail(error: FlareSdkException): void {
        if (!finish()) return;
        reject(error);
        callback?.onFailure?.({
          clientMsgId: message.clientMsgId,
          reason: error.message,
          error: {
            code: error.code,
            message: error.message,
            operation: error.operation,
            details: error.details ?? {},
            machineReason: error.machineReason,
            retryable: error.retryable,
            kind: error.sendFailureKind,
          },
        });
      }

      function handleAck(ack: SendMessageResponse): void {
        if (ack.clientMsgId !== message.clientMsgId || ack.conversationId !== message.conversationId) return;
        if (ack.stage === MessageSendStage.Persisted && finish()) {
          resolve();
          callback?.onSuccess?.({ ack });
        } else if (ack.stage === MessageSendStage.Failed) {
          fail(new FlareSdkException(
            String(ack.errorCode || "send_ack_failed"),
            ack.errorMessage || ack.errorDetail?.message || translateFlare("toast.sendFailed"),
            "message.send",
            { remoteCode: String(ack.errorCode) },
            { machineReason: ack.errorDetail?.reason, remoteCode: ack.errorCode },
          ));
        }
      }

      const subscription = client.events.addEventListener({
        onMessageSendAck: ({ ack }) => handleAck(ack),
        onMessageSendFailed: ({ clientMsgId, reason, error }) => {
          if (clientMsgId !== message.clientMsgId) return;
          fail(new FlareSdkException(
            error?.code ?? "send_failed",
            error?.message || reason || translateFlare("toast.sendFailed"),
            error?.operation ?? "message.send",
            error?.details,
            { machineReason: error?.machineReason, retryable: error?.retryable, sendFailureKind: error?.kind },
          ));
        },
      });

      // Queued and accepted are intermediate stages. If a terminal event is missed,
      // release the observer; the Core timeline continues to reflect delivery.
      const timeout = setTimeout(() => {
        if (finish()) resolve();
      }, SEND_PENDING_SAFETY_MS);

      void client.messages.sendMessage({ message }).then(handleAck, (error: unknown) => {
        fail(FlareSdkException.fromBindingError(error, "message.send") ?? new FlareSdkException(
          "send_failed",
          error instanceof Error ? error.message : String(error),
          "message.send",
        ));
      });
    });
  }

  async function buildTypedMessage(request: BuildAndSendMessageRequest): Promise<Message> {
    const params = request.params ?? {};
    const op = String(request.op);
    switch (op) {
      case MessageBuildOp.CreateText:
        return client.messageBuilder.buildText({
          conversationId: request.conversationId,
          text: requiredStringParam(params, "text"),
          mentionUsers: stringListParam(params, "mentionUsers"),
        });
      case MessageBuildOp.CreateEmoji:
        return client.messageBuilder.buildEmoji({
          conversationId: request.conversationId,
          emoji: requiredStringParam(params, "emoji"),
        });
      case MessageBuildOp.CreateSticker:
        return client.messageBuilder.buildSticker({
          conversationId: request.conversationId,
          stickerId: requiredStringParam(params, "stickerId"),
          packageId: optionalStringParam(params, "packageId"),
        });
      case MessageBuildOp.CreateImage:
        return client.messageBuilder.buildImage({
          conversationId: request.conversationId,
          source: mediaSourceParam(params, "source"),
          payload: optionalRecordParam<ImageContentPayload>(params, "payload"),
        });
      case MessageBuildOp.CreateImageGroup:
        {
          const payload = recordParam(params, "payload") as Partial<ImageGroupContentPayload>;
          if (!Array.isArray(payload.images) || payload.images.length === 0) {
            throw new Error("payload.images is required");
          }
          return client.messageBuilder.buildImageGroup({
            conversationId: request.conversationId,
            payload: payload as ImageGroupContentPayload,
          });
        }
      case MessageBuildOp.CreateVideo:
        return client.messageBuilder.buildVideo({
          conversationId: request.conversationId,
          source: mediaSourceParam(params, "source"),
          payload: optionalRecordParam<VideoContentPayload>(params, "payload"),
        });
      case MessageBuildOp.CreateAudio:
        return client.messageBuilder.buildAudio({
          conversationId: request.conversationId,
          source: mediaSourceParam(params, "source"),
          payload: optionalRecordParam<AudioContentPayload>(params, "payload"),
        });
      case MessageBuildOp.CreateFile:
        return client.messageBuilder.buildFile({
          conversationId: request.conversationId,
          source: mediaSourceParam(params, "source"),
          payload: optionalRecordParam<FileContentPayload>(params, "payload"),
        });
      case MessageBuildOp.CreateLocation:
        return client.messageBuilder.buildLocation({
          conversationId: request.conversationId,
          latitude: requiredNumberParam(params, "latitude"),
          longitude: requiredNumberParam(params, "longitude"),
          title: optionalStringParam(params, "title"),
          address: optionalStringParam(params, "address"),
        });
      case MessageBuildOp.CreateLinkCard:
        return client.messageBuilder.buildLinkCard({
          conversationId: request.conversationId,
          url: requiredStringParam(params, "url"),
          title: optionalStringParam(params, "title"),
          description: optionalStringParam(params, "description"),
          thumbnailUrl: optionalStringParam(params, "thumbnailUrl"),
          siteName: optionalStringParam(params, "siteName"),
        });
      case MessageBuildOp.CreateCard:
        return client.messageBuilder.buildCard({
          conversationId: request.conversationId,
          id: requiredStringParam(params, "id"),
          cardType: optionalStringParam(params, "cardType"),
          title: optionalStringParam(params, "title"),
          subtitle: optionalStringParam(params, "subtitle"),
          avatar: optionalStringParam(params, "avatar"),
        });
      case MessageBuildOp.CreateRichDoc:
        {
          const markdownSource = optionalStringParam(params, "markdown");
          const docJsonSource = optionalStringParam(params, "docJson");
          const htmlSource = optionalStringParam(params, "html");
          const normalized = docJsonSource
            ? await client.messageBuilder.normalizeRichDocFromDocJson({
              docJson: docJsonSource,
            })
            : htmlSource
              ? await client.messageBuilder.normalizeRichDocFromHtml({
                html: htmlSource,
              })
              : await client.messageBuilder.normalizeRichDocFromMarkdown({
                markdown: markdownSource ?? requiredStringParam(params, "markdown"),
              });
          const sourcePayloadBase = normalized.sourcePayload
            ? Object.fromEntries(
              Object.entries(normalized.sourcePayload)
                .map(([entryKey, entryValue]) => [entryKey, String(entryValue ?? "")] as const),
            )
            : {};
          const sourcePayload = markdownSource
            ? { ...sourcePayloadBase, markdown: markdownSource }
            : Object.keys(sourcePayloadBase).length
              ? sourcePayloadBase
              : undefined;
          return client.messageBuilder.buildRichDoc({
            conversationId: request.conversationId,
            docJson: normalized.docJson,
            contentSchema: normalized.contentSchema,
            plainText: normalized.plainText,
            inputFormat: normalized.inputFormat,
            sourcePayload,
            title: optionalStringParam(params, "title"),
            searchText: normalized.searchText,
            renderHintsJson: JSON.stringify(normalized.renderHints),
          });
        }
      case MessageBuildOp.CreateQuote:
        return client.messageBuilder.buildQuote({
          conversationId: request.conversationId,
          quotedMessageId: requiredStringParam(params, "quotedMessageId"),
          text: requiredStringParam(params, "text"),
          quotedSenderId: optionalStringParam(params, "quotedSenderId"),
          quotedTextPreview: optionalStringParam(params, "quotedTextPreview"),
          quotedContent: messageContentParam(params, "quotedContent"),
        });
      case MessageBuildOp.CreateThreadReply:
        return client.messageBuilder.buildThreadReply({
          conversationId: request.conversationId,
          threadId: requiredStringParam(params, "threadId"),
          text: requiredStringParam(params, "text"),
        });
      case MessageBuildOp.CreateSystem:
        return client.messageBuilder.buildSystem({
          conversationId: request.conversationId,
          eventKind: requiredStringParam(params, "eventKind"),
          body: requiredStringParam(params, "body"),
        });
      case MessageBuildOp.CreateNotification:
        return client.messageBuilder.buildNotification({
          conversationId: request.conversationId,
          title: requiredStringParam(params, "title"),
          body: requiredStringParam(params, "body"),
        });
      case MessageBuildOp.CreateCustom:
        return client.messageBuilder.buildCustom({
          conversationId: request.conversationId,
          type: requiredStringParam(params, "type"),
        });
      case MessageBuildOp.CreatePlaceholder:
        return client.messageBuilder.buildPlaceholder({
          conversationId: request.conversationId,
          reason: requiredStringParam(params, "reason"),
        });
      case MessageBuildOp.CreateWithContent: {
        const message = await client.messageBuilder.buildWithContent({
          conversationId: request.conversationId,
          content: {
            contentType: contentTypeParam(params),
            data: recordParam(params, "data"),
          },
        });
        // `create_with_content` never uploads: the caller names the local sources `send` uploads first.
        const pendingUploads = mediaSourceListParam(params, "pendingUploads");
        return pendingUploads.length && message.localState
          ? { ...message, localState: { ...message.localState, pendingUploads } }
          : message;
      }
      default:
        throw new FlareSdkException(
          "invalidParameter",
          `unsupported message builder op: ${op}`,
          "message_builder.build",
          { op },
        );
    }
  }

  async function searchMessages(request: {
    conversationId?: string;
    keyword: string;
    kinds?: readonly MessageSearchKind[];
    limit?: number;
    includeRecalled?: boolean;
    fromTime?: number;
    toTime?: number;
  }): Promise<readonly Message[]> {
    const query = {
      conversationId: request.conversationId,
      keyword: request.keyword,
      fromTime: request.fromTime,
      toTime: request.toTime,
      kinds: request.kinds ? [...request.kinds] : [],
      limit: request.limit ?? 50,
      includeRecalled: request.includeRecalled ?? false,
    };
    const response = await client.messages.searchMessagesByQuery(query);
    return response.messages;
  }

  async function dispatchMessage(op: string, params: Record<string, unknown>): Promise<Record<string, unknown>> {
    return await client.messages.dispatchMessage({ op, params }) as Record<string, unknown>;
  }

  return {
    sendMessageUntilSettled,
    buildTypedMessage,
    searchMessages,
    dispatchMessage,
  };
}
