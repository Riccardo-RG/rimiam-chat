"use client";
import { useLayoutEffect, useState, type SetStateAction } from "react";
import { z } from "zod";
import { conversationReferenceSchema } from "../contracts/activity";

export const messageDraftSchema = z.object({
  text: z.string(),
  scope: z.string().default(""),
  ask: z.boolean().optional(),
  groupOnly: z.boolean().optional(),
});
export const mentionsDraftSchema = z.array(z.string());
export const referenceDraftSchema = z
  .object({
    reference: conversationReferenceSchema,
    title: z.string(),
    displayVersion: z.number().optional(),
  })
  .nullable();
const submittedDraftSchema = messageDraftSchema.extend({
  files: z.array(z.string()),
  quoteId: z.string().nullable(),
  reference: conversationReferenceSchema.nullable(),
  mentions: mentionsDraftSchema,
});
export type SubmittedDraft = z.infer<typeof submittedDraftSchema>;

export function readSubmittedDraft(raw: string): SubmittedDraft | null {
  try {
    return submittedDraftSchema.parse(JSON.parse(raw));
  } catch {
    // A corrupt hint must not clear current text or block receipt recovery.
    return null;
  }
}

// Reload recovery within one tab and authenticated session. These local values
// never authorize a send: the journal and server receipt own the operation.
export function useTabDraft<T>(key: string, empty: T, schema: z.ZodType<T>) {
  function read(): T {
    try {
      const raw = sessionStorage.getItem(key);
      return raw === null ? empty : schema.parse(JSON.parse(raw));
    } catch {
      return empty;
    }
  }
  const [entry, setEntry] = useState(() => ({ key, value: read() }));
  if (entry.key !== key) setEntry({ key, value: read() });
  useLayoutEffect(() => {
    if (entry.key !== key) return;
    try {
      if (
        entry.value === null ||
        (Array.isArray(entry.value) && !entry.value.length) ||
        (typeof entry.value === "object" &&
          "text" in entry.value &&
          !entry.value.text)
      )
        sessionStorage.removeItem(key);
      else sessionStorage.setItem(key, JSON.stringify(entry.value));
    } catch {
      /* An unavailable browser store still permits the in-memory editor. */
    }
  }, [key, entry]);
  function setValue(next: SetStateAction<T>) {
    setEntry((current) => {
      if (current.key !== key) return current;
      const value =
        typeof next === "function"
          ? (next as (state: T) => T)(current.value)
          : next;
      return Object.is(value, current.value) ? current : { key, value };
    });
  }
  return [entry.key === key ? entry.value : empty, setValue] as const;
}
