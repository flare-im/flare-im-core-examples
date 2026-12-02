import { describe, expect, it, vi } from "vitest";
import { FlareSdkException, MessageSendStage } from "@flare-im/sdk/web";
import type { FlareImClient, Message, SendMessageResponse } from "@flare-im/sdk/web";
import { createCoreMessageGateway } from "./coreMessageGateway";
import { SEND_PENDING_SAFETY_MS } from "./coreClientSupport";

const message = { clientMsgId: "client-1", conversationId: "conversation-1" } as Message;
const queued: SendMessageResponse = {
  ...message,
  ackId: "client-1",
  serverId: "",
  seq: 0,
  timestamp: 0,
  success: true,
  stage: MessageSendStage.Queued,
  errorCode: 0,
  errorMessage: "",
};
const persisted: SendMessageResponse = {
  ...queued,
  serverId: "server-1",
  seq: 7,
  stage: MessageSendStage.Persisted,
};

function observeSend(response: () => Promise<SendMessageResponse> = async () => queued) {
  let listener!: Parameters<FlareImClient["events"]["addEventListener"]>[0];
  const unsubscribe = vi.fn();
  const client = {
    events: {
      addEventListener(value: typeof listener) {
        listener = value;
        return { id: "send", unsubscribe };
      },
    },
    messages: { sendMessage: response },
  } as unknown as FlareImClient;
  const onSuccess = vi.fn();
  const onFailure = vi.fn();
  const done = createCoreMessageGateway(client).sendMessageUntilSettled(message, { onSuccess, onFailure });
  return { listener, unsubscribe, onSuccess, onFailure, done };
}

describe("Core workbench send receipts", () => {
  it("keeps queued and accepted pending, then completes once on the matching persisted ACK", async () => {
    const send = observeSend();
    await Promise.resolve();
    send.listener.onMessageSendAck?.({ ack: { ...persisted, stage: MessageSendStage.Accepted } });
    send.listener.onMessageSendAck?.({ ack: { ...persisted, conversationId: "another-conversation" } });
    expect(send.onSuccess).not.toHaveBeenCalled();
    expect(send.onFailure).not.toHaveBeenCalled();
    expect(send.unsubscribe).not.toHaveBeenCalled();

    send.listener.onMessageSendAck?.({ ack: persisted });
    await send.done;
    send.listener.onMessageSendAck?.({ ack: persisted });
    expect(send.onSuccess).toHaveBeenCalledExactlyOnceWith({ ack: persisted });
    expect(send.onFailure).not.toHaveBeenCalled();
    expect(send.unsubscribe).toHaveBeenCalledOnce();
  });

  it("reports a terminal rejection once when both the failed ACK and failure event arrive", async () => {
    const send = observeSend();
    const rejected = expect(send.done).rejects.toMatchObject({
      message: "Message blocked",
      machineReason: "TEST_REJECTED",
    });
    send.listener.onMessageSendFailed?.({ clientMsgId: "another-message", reason: "Unrelated" });
    send.listener.onMessageSendAck?.({ ack: {
      ...queued,
      stage: MessageSendStage.Failed,
      success: false,
      errorCode: 9,
      errorMessage: "Message blocked",
      errorDetail: { code: 9, reason: "TEST_REJECTED", message: "Message blocked", track: "" },
    } });
    send.listener.onMessageSendFailed?.({ clientMsgId: message.clientMsgId, reason: "Message blocked" });
    await rejected;
    expect(send.onFailure).toHaveBeenCalledExactlyOnceWith(expect.objectContaining({
      clientMsgId: message.clientMsgId,
      reason: "Message blocked",
    }));
    expect(send.onSuccess).not.toHaveBeenCalled();
    expect(send.unsubscribe).toHaveBeenCalledOnce();
  });

  it("surfaces a terminal failure event even without an ACK", async () => {
    const send = observeSend();
    const rejected = expect(send.done).rejects.toThrow("Transport exhausted");
    send.listener.onMessageSendFailed?.({ clientMsgId: message.clientMsgId, reason: "Transport exhausted" });
    await rejected;
    expect(send.onFailure).toHaveBeenCalledOnce();
    expect(send.unsubscribe).toHaveBeenCalledOnce();
  });

  it("surfaces SDK invocation errors and removes the observer", async () => {
    const error = new FlareSdkException("invalidParameter", "Invalid message");
    const send = observeSend(async () => { throw error; });
    await expect(send.done).rejects.toBe(error);
    expect(send.onFailure).toHaveBeenCalledOnce();
    expect(send.unsubscribe).toHaveBeenCalledOnce();
  });

  it("releases the observer without reporting failure if no terminal event arrives", async () => {
    vi.useFakeTimers();
    try {
      const send = observeSend();
      await vi.advanceTimersByTimeAsync(SEND_PENDING_SAFETY_MS);
      await send.done;
      expect(send.onSuccess).not.toHaveBeenCalled();
      expect(send.onFailure).not.toHaveBeenCalled();
      expect(send.unsubscribe).toHaveBeenCalledOnce();
    } finally {
      vi.useRealTimers();
    }
  });
});
