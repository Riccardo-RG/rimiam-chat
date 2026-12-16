"use client";

import { useCallback, useEffect, useId, useRef, useState } from "react";
import { z } from "zod";
import {
  diaryPageSchema,
  diaryReceiptSchema,
  type DiaryPage,
  type DiarySourceMessage,
  type DiaryInput,
} from "../contracts/diary";
import { localizedDate } from "../shared/i18n/date";
import { beforeReleaseReload } from "../shared/web-release";
import { api, errorText } from "./api";
import { ArchiveAudience, EmptyArchive } from "./archive";
import archive from "./archive.module.css";
import { LoadingStatus } from "./loading-status";
import { useUiLanguage } from "./ui-language";
import { WorkspaceIcon } from "./workspace-icon";
import styles from "./workspace-diary.module.css";

const date = localizedDate({ day: "numeric", month: "long", year: "numeric" });
const time = localizedDate({ hour: "2-digit", minute: "2-digit" });
const releaseDraftKey = "rimiam:diary-release-draft";
const releaseDraft = z.object({
  sessionId: z.string(),
  workspace: z.string(),
  draft: z.object({ id: z.uuid(), body: z.string().min(1).max(2000) }),
});

function takeReleaseDraft(sessionId: string, workspace: string) {
  try {
    const raw = sessionStorage.getItem(releaseDraftKey);
    if (raw === null) return null;
    sessionStorage.removeItem(releaseDraftKey);
    const note = releaseDraft.parse(JSON.parse(raw));
    if (note.sessionId === sessionId && note.workspace === workspace)
      return note.draft;
  } catch {
    // A restricted browser or an unreadable checkpoint must still open the diary.
  }
  return null;
}

export function WorkspaceDiary({
  workspace,
  actor,
  sessionId,
  personal = false,
  sharedEntry,
  openMessage,
}: {
  workspace: string;
  actor: string;
  sessionId: string;
  personal?: boolean;
  /** Refresh a docked journal after saving from chat without remounting its draft. */
  sharedEntry?: string;
  openMessage: (source: DiarySourceMessage) => void;
}) {
  const { t, locale } = useUiLanguage();
  const explanation = useId();
  const noteInputId = useId();
  const [pages, setPages] = useState<string[]>([]);
  const before = pages.at(-1);
  const path = `/api/v1/workspaces/${workspace}/diary`;
  const url = before ? path + "?" + new URLSearchParams({ before }) : path;
  const [page, setPage] = useState<{
    url: string;
    data?: DiaryPage;
    error?: string;
  }>();
  const [refresh, setRefresh] = useState(0);
  const [draft, setDraft] = useState<{ id: string; body: string } | null>(null);
  const firstRead = useRef(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");
  const pending = useRef<AbortController | null>(null);
  const addButton = useRef<HTMLButtonElement>(null);
  const restoreFocus = useRef(false);
  const diary = useRef<HTMLElement>(null);
  const focusPage = useRef(false);
  const input = useRef<HTMLTextAreaElement>(null);
  const resetIfAccountChanged = useCallback((cause: unknown) => {
    if (
      !(cause instanceof Error) ||
      !["AUTH_CONTEXT_CHANGED", "AUTHENTICATION_REQUIRED"].includes(
        cause.message,
      )
    )
      return false;
    setPage(undefined);
    setDraft(null);
    setError("");
    setNotice("");
    window.location.replace("/");
    return true;
  }, []);
  useEffect(() => {
    if (!draft?.body) return;
    function keepDraft() {
      try {
        sessionStorage.setItem(
          releaseDraftKey,
          JSON.stringify({ sessionId, workspace, draft }),
        );
      } catch {
        // The release dialog already warns that unsaved edits may be lost.
      }
    }
    window.addEventListener(beforeReleaseReload, keepDraft);
    return () => window.removeEventListener(beforeReleaseReload, keepDraft);
  }, [sessionId, workspace, draft]);
  useEffect(() => {
    const controller = new AbortController();
    void api<unknown>(url, undefined, controller.signal)
      .then((result) => {
        const data = diaryPageSchema.parse(result);
        if (controller.signal.aborted) return;
        const recovered = firstRead.current
          ? takeReleaseDraft(sessionId, workspace)
          : null;
        firstRead.current = false;
        if (!data.canWrite) setDraft(null);
        else if (recovered) setDraft(recovered);
        setPage({ url, data });
      })
      .catch((cause) => {
        if (controller.signal.aborted || resetIfAccountChanged(cause)) return;
        if (
          cause instanceof Error &&
          cause.message === "WORKSPACE_ACCESS_DENIED"
        ) {
          takeReleaseDraft(sessionId, workspace);
          setDraft(null);
        }
        setPage({ url, error: errorText(cause) });
      });
    return () => controller.abort();
  }, [url, refresh, resetIfAccountChanged, sessionId, workspace, sharedEntry]);
  useEffect(() => () => pending.current?.abort(), []);
  const editing = !!draft;
  useEffect(() => {
    if (editing) input.current?.focus();
    else if (!saving && restoreFocus.current) {
      restoreFocus.current = false;
      addButton.current?.focus({ preventScroll: true });
    }
  }, [editing, saving]);
  const view = page?.url === url ? page : undefined;
  const data = view?.data;
  useEffect(() => {
    if (view && focusPage.current) {
      focusPage.current = false;
      diary.current?.focus();
    }
  }, [view]);

  function closeDraft() {
    restoreFocus.current = true;
    setDraft(null);
  }

  async function save(change: DiaryInput) {
    if (pending.current || !data?.canWrite) return;
    const controller = new AbortController();
    pending.current = controller;
    setSaving(true);
    setError("");
    setNotice("");
    try {
      const receipt = diaryReceiptSchema.parse(
        await api<unknown>(
          path,
          { ...change, expectedActorId: actor },
          controller.signal,
        ),
      );
      if (controller.signal.aborted) return;
      if (change.action === "create") {
        closeDraft();
        setPages([]);
        setNotice(t("Nota salvata."));
      } else {
        setPage((current) => {
          if (current?.url !== url || !current.data) return current;
          const entries =
            change.action === "link_entry"
              ? current.data.entries.map((entry) =>
                  entry.id === receipt.id
                    ? { ...entry, individuallyLinked: change.linked }
                    : entry,
                )
              : current.data.entries;
          return {
            url,
            data: {
              ...current.data,
              entries,
              linked: receipt.linked,
              version: receipt.version,
            },
          };
        });
        if (change.action === "link_entry") {
          setNotice(
            t(
              change.linked
                ? "Nota aggiunta al contesto."
                : "Nota rimossa dal contesto.",
            ),
          );
        } else {
          setNotice(
            t(
              receipt.linked
                ? "Diario collegato."
                : "Selezione per nota attiva.",
            ),
          );
        }
      }
      setRefresh((n) => n + 1);
    } catch (cause) {
      if (controller.signal.aborted || resetIfAccountChanged(cause)) return;
      if (
        cause instanceof Error &&
        cause.message === "COMMAND_ID_REUSED" &&
        change.action === "create"
      ) {
        setDraft({ id: crypto.randomUUID(), body: change.body });
        setPages([]);
        setError(
          t(
            "La prima nota è già salvata. Puoi salvare le modifiche come nuova nota.",
          ),
        );
      } else {
        setError(
          cause instanceof Error && cause.message === "STATE_STALE"
            ? t(
                "La selezione delle note è cambiata. Controlla lo stato aggiornato.",
              )
            : errorText(cause),
        );
      }
      setRefresh((n) => n + 1);
    } finally {
      pending.current = null;
      if (!controller.signal.aborted) setSaving(false);
    }
  }

  const days = new Map<string, DiaryPage["entries"]>();
  for (const entry of data?.entries ?? []) {
    const day = date(locale).format(new Date(entry.createdAt));
    const group = days.get(day);
    if (group) group.push(entry);
    else days.set(day, [entry]);
  }

  return (
    <section
      className={styles.diary}
      data-editing={editing || undefined}
      ref={diary}
      tabIndex={-1}
      aria-busy={saving}
      aria-label={t(personal ? "Diario personale" : "Diario dello spazio")}
    >
      <header className={styles.header}>
        <ArchiveAudience personal={personal}>
          {t(
            personal
              ? "Note visibili solo a te."
              : "Note visibili ai partecipanti dello spazio.",
          )}
        </ArchiveAudience>
        {data?.canWrite && !editing && (
          <button
            type="button"
            data-action="primary"
            ref={addButton}
            disabled={saving}
            onClick={() => {
              setError("");
              setNotice("");
              setDraft({ id: crypto.randomUUID(), body: "" });
            }}
          >
            <WorkspaceIcon name="plus" />
            {t("Aggiungi nota")}
          </button>
        )}
      </header>
      {!view && <LoadingStatus label={t("Apertura del diario…")} />}
      {view?.error && (
        <p role="alert">
          {view.error}{" "}
          <button className="quiet" onClick={() => setRefresh((n) => n + 1)}>
            {t("Riprova")}
          </button>
        </p>
      )}
      {data && (
        <>
          {data.canWrite && draft && (
            <form
              className={styles.form}
              onSubmit={(event) => {
                event.preventDefault();
                if (draft.body.trim())
                  void save({
                    action: "create",
                    id: draft.id,
                    body: draft.body.trim(),
                  });
              }}
            >
              <label htmlFor={noteInputId}>{t("Testo della nota")}</label>
              <textarea
                id={noteInputId}
                ref={input}
                value={draft.body}
                rows={4}
                maxLength={2000}
                required
                readOnly={saving}
                onChange={(event) =>
                  setDraft({ ...draft, body: event.target.value })
                }
              />
              <div className={styles.actions}>
                <button
                  data-action="primary"
                  disabled={saving || !draft.body.trim()}
                >
                  {t("Salva nota")}
                </button>
                <button
                  type="button"
                  className="quiet"
                  disabled={saving}
                  onClick={closeDraft}
                >
                  {t("Annulla")}
                </button>
              </div>
            </form>
          )}
          <div
            className={styles.settings}
            data-linked={data.linked || undefined}
          >
            <label>
              <WorkspaceIcon name="context" />
              <span className={styles.toggle}>
                <input
                  type="checkbox"
                  role="switch"
                  aria-describedby={explanation}
                  checked={data.linked}
                  disabled={!data.canWrite || saving}
                  onChange={(event) =>
                    void save({
                      action: "link",
                      linked: event.target.checked,
                      expectedVersion: data.version,
                    })
                  }
                />
                <span className={styles.track} aria-hidden="true" />
              </span>
              {t("Collega tutto il diario")}
            </label>
            <p id={explanation}>
              {t(
                data.linked
                  ? "L’assistente può consultare tutte le note presenti e future. Scollegando il diario si torna alle note scelte singolarmente."
                  : "L’assistente può consultare solo le note aggiunte al contesto.",
              )}
            </p>
          </div>
          {days.size === 0 && !editing && (
            <EmptyArchive icon="diary">
              {t("Nessuna nota nel diario.")}
            </EmptyArchive>
          )}
          {Array.from(days, ([day, entries]) => (
            <section className={styles.day} key={day}>
              <h3 className={archive.day}>{day}</h3>
              <ul>
                {entries.map((entry) => (
                  <li key={entry.id}>
                    <header id={`${noteInputId}-by-${entry.id}`}>
                      <strong dir="auto">{entry.authorName}</strong>{" "}
                      <time dateTime={entry.createdAt}>
                        {time(locale).format(new Date(entry.createdAt))}
                      </time>
                    </header>
                    <p dir="auto">{entry.body}</p>
                    <footer>
                      {entry.sourceMessage ? (
                        <button
                          type="button"
                          className={`quiet ${styles.noteLink}`}
                          disabled={saving || editing}
                          aria-describedby={`${noteInputId}-by-${entry.id}`}
                          onClick={() => openMessage(entry.sourceMessage!)}
                        >
                          <WorkspaceIcon name="chat" />
                          {t("Vai al messaggio")}
                        </button>
                      ) : (
                        entry.sourceMessage === null && (
                          <span className={styles.noteState}>
                            {t("Il messaggio originale non è più disponibile.")}
                          </span>
                        )
                      )}
                      {data.canWrite && !data.linked ? (
                        <button
                          type="button"
                          className={`quiet ${styles.noteLink}`}
                          data-linked={entry.individuallyLinked || undefined}
                          aria-disabled={saving || undefined}
                          aria-describedby={`${noteInputId}-by-${entry.id}`}
                          onClick={() =>
                            void save({
                              action: "link_entry",
                              id: entry.id,
                              linked: !entry.individuallyLinked,
                              expectedVersion: data.version,
                            })
                          }
                        >
                          <WorkspaceIcon
                            name={entry.individuallyLinked ? "check" : "link"}
                          />
                          {t(
                            entry.individuallyLinked
                              ? "Rimuovi dal contesto"
                              : "Aggiungi al contesto",
                          )}
                        </button>
                      ) : (
                        <span className={styles.noteState}>
                          {(data.linked || entry.individuallyLinked) && (
                            <WorkspaceIcon name="check" />
                          )}
                          {t(
                            data.linked
                              ? "Inclusa con tutto il diario"
                              : entry.individuallyLinked
                                ? "Nel contesto"
                                : "Fuori dal contesto",
                          )}
                        </span>
                      )}
                    </footer>
                  </li>
                ))}
              </ul>
            </section>
          ))}
          {(before || data.next) && (
            <nav className={styles.actions} aria-label={t("Pagine del diario")}>
              {before && (
                <button
                  type="button"
                  className="quiet"
                  disabled={saving}
                  onClick={() => {
                    focusPage.current = true;
                    setPages((items) => items.slice(0, -1));
                  }}
                >
                  {t("Note più recenti")}
                </button>
              )}
              {data.next && (
                <button
                  type="button"
                  className="quiet"
                  disabled={saving}
                  onClick={() => {
                    focusPage.current = true;
                    setPages((items) => [...items, data.next!]);
                  }}
                >
                  {t("Note precedenti")}
                </button>
              )}
            </nav>
          )}
        </>
      )}
      {error && <p role="alert">{error}</p>}
      <p role="status" className="sr-only">
        {saving ? t("Salvataggio…") : notice}
      </p>
    </section>
  );
}
