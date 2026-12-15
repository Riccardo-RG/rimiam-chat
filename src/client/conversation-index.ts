import { useMemo } from "react";
import type { Snapshot } from "../contracts/web-snapshot";
import type { ConversationHandoff } from "../contracts/conversation-handoff";

// Keep the focused timeline separate while resolving replies against the latest
// authorized snapshot first (including withdrawals).
export function useConversationIndex(
  snapshot: Snapshot | null | undefined,
  focusedMessages: Snapshot["messages"] | undefined,
  handoffs: ConversationHandoff[],
) {
  const displayedMessages = useMemo(
    () => focusedMessages ?? snapshot?.messages ?? [],
    [focusedMessages, snapshot?.messages],
  );
  const timelineKeys = useMemo(
    () => displayedMessages.map((message) => message.id).join(":"),
    [displayedMessages],
  );
  const messagesById = useMemo(() => {
    const byId = new Map(snapshot?.messages.map((row) => [row.id, row]));
    if (focusedMessages)
      for (const row of focusedMessages)
        if (!byId.has(row.id)) byId.set(row.id, row);
    return byId;
  }, [snapshot?.messages, focusedMessages]);
  const sourcesById = useMemo(
    () => new Map(snapshot?.sources.map((s) => [s.id, s])),
    [snapshot?.sources],
  );
  const handoffsByMessage = useMemo(() => {
    const groups = new Map<string, ConversationHandoff[]>();
    for (const item of handoffs) {
      const current = groups.get(item.sourceMessageId);
      if (current) current.push(item);
      else groups.set(item.sourceMessageId, [item]);
    }
    return groups;
  }, [handoffs]);
  const documentSources = useMemo(
    () =>
      new Map(
        snapshot?.sources
          .filter((s) => s.kind === "document")
          .map((s) => [s.id, s]),
      ),
    [snapshot?.sources],
  );
  const filesByMessage = useMemo(() => {
    const result = new Map<string, Snapshot["sources"]>();
    for (const file of documentSources.values()) {
      if (!file.shared_message_id) continue;
      const files = result.get(file.shared_message_id) ?? [];
      files.push(file);
      result.set(file.shared_message_id, files);
    }
    for (const files of result.values())
      files.sort(
        (a, b) => (a.attachment_position ?? 0) - (b.attachment_position ?? 0),
      );
    return result;
  }, [documentSources]);
  return {
    displayedMessages,
    timelineKeys,
    messagesById,
    sourcesById,
    handoffsByMessage,
    documentSources,
    filesByMessage,
  };
}
