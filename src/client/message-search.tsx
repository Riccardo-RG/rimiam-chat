"use client";
import { foldChatSearch } from "@/shared/conversation-presentation";
import { useId, useMemo, useRef, useState } from "react";
import type { Snapshot } from "../contracts/web-snapshot";
import type { DirectView } from "../contracts/direct-chat";
import { DismissButton } from "./dismiss-button";
import { WorkspaceIcon } from "./workspace-icon";
import { useUiLanguage } from "./ui-language";
import styles from "./message-search.module.css";

type Row = Snapshot["messages"][number] | DirectView["messages"][number];
const pageSize = 30;
export function focusChatMessage(id: string) {
  const element = document.getElementById("source-" + id);
  if (!element) return false;
  element.scrollIntoView({ block: "center" });
  element.focus({ preventScroll: true });
  const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  element.animate(
    [
      {
        backgroundColor:
          "color-mix(in srgb, var(--navigation-ink) 13%, transparent)",
      },
      { backgroundColor: "transparent" },
    ],
    { duration: 1250, easing: reduced ? "step-end" : "ease-in" },
  );
  return true;
}

export function MessageSearch({
  messages,
  jump = focusChatMessage,
}: {
  messages: readonly Row[];
  jump?: (id: string) => void;
}) {
  const { t, locale } = useUiLanguage();
  const dialog = useRef<HTMLDialogElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const title = useId();
  const [query, setQuery] = useState("");
  const [limit, setLimit] = useState(pageSize);
  const term = foldChatSearch(query.trim());
  const formatter = useMemo(
    () =>
      new Intl.DateTimeFormat(locale, {
        dateStyle: "short",
        timeStyle: "short",
      }),
    [locale],
  );
  // Search only the current projection. Never retain withdrawn texts in an index.
  const matches = useMemo(() => {
    const results = [];
    if (term) {
      for (
        let i = messages.length - 1;
        i >= 0 && results.length <= limit;
        i--
      ) {
        const m = messages[i];
        if (m.deleted) continue;
        const direct = "text" in m;
        const author = direct ? m.name : m.author_name;
        const body = direct
          ? m.text || m.files.map((f) => f.filename).join(", ")
          : m.content;
        const index = foldChatSearch(body).indexOf(term);
        if (index < 0 && !foldChatSearch(author).includes(term)) continue;
        const start = Math.max(0, index - 40);
        results.push({
          id: m.id,
          author,
          date: direct ? m.sentAt : m.created_at,
          text:
            (start ? "…" : "") +
            body.slice(start, start + 180) +
            (body.length > start + 180 ? "…" : ""),
        });
      }
    }
    return results;
  }, [messages, term, limit]);
  const label = t("Cerca nella chat");
  return (
    <>
      <button
        type="button"
        className={`quiet ${styles.trigger}`}
        aria-label={label}
        title={label}
        aria-haspopup="dialog"
        onClick={(e) => {
          e.currentTarget.focus({ preventScroll: true });
          dialog.current?.showModal();
          field.current?.focus();
        }}
      >
        <WorkspaceIcon name="search" />
      </button>
      <dialog
        className={styles.search}
        ref={dialog}
        aria-labelledby={title}
        onClose={() => {
          setQuery("");
          setLimit(pageSize);
        }}
        onClick={(event) => {
          if (event.target === event.currentTarget) dialog.current?.close();
        }}
      >
        <div className={styles.sheet}>
          <header>
            <h2 id={title}>{label}</h2>
            <DismissButton onClick={() => dialog.current?.close()} />
          </header>
          <input
            type="search"
            ref={field}
            aria-label={t("Testo o autore")}
            placeholder={t("Testo o autore")}
            autoComplete="off"
            maxLength={200}
            value={query}
            onChange={(event) => {
              setQuery(event.target.value);
              setLimit(pageSize);
            }}
            onKeyDown={(event) => {
              // Chromium otherwise clears the field and keeps the dialog open.
              if (event.key === "Escape" && !event.nativeEvent.isComposing) {
                event.preventDefault();
                event.stopPropagation();
                dialog.current?.close();
                return;
              }
              if (
                event.key === "Enter" &&
                !event.nativeEvent.isComposing &&
                matches[0]
              ) {
                event.preventDefault();
                dialog.current?.close();
                jump(matches[0].id);
              }
            }}
          />
          <p role="status">
            {!term
              ? t("Cerca tra i messaggi di questa conversazione.")
              : matches.length
                ? t(
                    "Risultati · {0}",
                    matches.length > limit ? limit + "+" : matches.length,
                  )
                : t("Nessun messaggio trovato.")}
          </p>
          {matches.length > 0 && (
            <div className={styles.results} key={term}>
              {matches.slice(0, limit).map((m) => (
                <button
                  key={m.id}
                  type="button"
                  onClick={() => {
                    dialog.current?.close();
                    jump(m.id);
                  }}
                >
                  <span>
                    <strong>{m.author}</strong>
                    <time dateTime={m.date}>
                      {formatter.format(new Date(m.date))}
                    </time>
                  </span>
                  <span>{m.text}</span>
                </button>
              ))}
              {matches.length > limit && (
                <button
                  type="button"
                  onClick={() => setLimit((n) => n + pageSize)}
                >
                  {t("Altri risultati")}
                </button>
              )}
            </div>
          )}
        </div>
      </dialog>
    </>
  );
}
