"use client";

import { useEffect, useState } from "react";
import { attachmentDraftScopes } from "./attachment-draft-store";

export const directDraftKey = (actor: string, id: string) =>
  "rimiam:direct-draft:" + actor + ":" + id;
export const spaceDraftKey = (session: string | undefined, id: string) =>
  "rimiam-draft:" + session + ":" + id;

type Room = { kind: "space" | "direct"; id: string };

// Keep preview text, search and sorting entirely separate from local drafts.
// Only report the presence of a draft for rooms in the signed-in directory.
async function savedDrafts(rooms: Room[], actor: string, session: string) {
  const found = new Set<string>();
  const scopes = new Map<string, string>();
  for (const { id, kind } of rooms) {
    const identity = kind + ":" + id;
    const direct = kind === "direct";
    const key = direct ? directDraftKey(actor, id) : spaceDraftKey(session, id);
    try {
      const raw = direct
        ? localStorage.getItem(key)
        : sessionStorage.getItem(key + ":message");
      const draft = raw && JSON.parse(raw);
      if (direct && draft?.attempt) continue;
      if (!direct && sessionStorage.getItem(key + ":receipt")) {
        const saved = sessionStorage.getItem(key + ":submitted");
        const sent = saved && JSON.parse(saved);
        if (
          sent &&
          sent.text === (draft?.text ?? "") &&
          (!draft ||
            (sent.scope === draft.scope &&
              !!sent.ask === !!draft.ask &&
              !!sent.groupOnly === !!draft.groupOnly))
        )
          continue;
      }
      if (typeof draft?.text === "string" && draft.text.trim()) {
        found.add(identity);
        continue;
      }
    } catch {
      // One unavailable or corrupted draft must not affect other rooms.
    }
    scopes.set(direct ? key : JSON.stringify([actor, id + ":all:"]), identity);
  }
  for (const key of await attachmentDraftScopes(scopes.keys()))
    found.add(scopes.get(key)!);
  return found;
}

export function useConversationDrafts(
  rooms: Room[],
  actor: string,
  session: string,
) {
  const [present, setPresent] = useState<Set<string>>(() => new Set());
  useEffect(() => {
    let revision = 0;
    function refresh() {
      const request = ++revision;
      void savedDrafts(rooms, actor, session).then((next) => {
        if (request === revision)
          setPresent((prev) =>
            prev.size === next.size && [...next].every((id) => prev.has(id))
              ? prev
              : next,
          );
      });
    }
    function changed(event: StorageEvent) {
      if (!event.key || event.key.startsWith(directDraftKey(actor, "")))
        refresh();
    }
    refresh();
    window.addEventListener("storage", changed);
    return () => {
      revision++;
      window.removeEventListener("storage", changed);
    };
  }, [rooms, actor, session]);
  return present;
}
