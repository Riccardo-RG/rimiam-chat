"use client";

import { useEffect, useId, useLayoutEffect, useRef, useState } from "react";
import { diaryPageSchema, diaryReceiptSchema } from "../contracts/diary";
import { personalSpaceResultSchema } from "../contracts/v1";
import { api, errorText } from "./api";
import { useUiLanguage } from "./ui-language";
import { WorkspaceIcon } from "./workspace-icon";
import styles from "./workspace-diary.module.css";

type Destination = {
  path: string;
  shared: boolean;
  version: number;
  linked: boolean;
};

export function MessageDiaryDialog({
  actor,
  workspace,
  name,
  messageId,
  canContribute,
  close,
}: {
  actor: string;
  workspace: string;
  name: string;
  messageId: string;
  canContribute: boolean;
  close: (notice?: string, sharedEntry?: string) => void;
}) {
  const { t } = useUiLanguage();
  const title = useId();
  const dialog = useRef<HTMLDialogElement>(null);
  const submit = useRef<AbortController | null>(null);
  const [id] = useState(() => crypto.randomUUID());
  const [body, setBody] = useState("");
  const [shared, setShared] = useState(false);
  const [ready, setDestination] = useState<Destination>();
  const destination = ready?.shared === shared ? ready : undefined;
  const [reload, setReload] = useState(0);
  const [saving, setSaving] = useState(false);
  const [uncertain, setUncertain] = useState(false);
  const [unavailable, setUnavailable] = useState(false);
  const [error, setError] = useState("");

  useLayoutEffect(() => {
    const element = dialog.current!;
    element.showModal();
    element.querySelector("h2")?.focus({ preventScroll: true });
    return () => {
      submit.current?.abort();
      element.close();
    };
  }, []);

  useEffect(() => {
    const controller = new AbortController();
    const { signal } = controller;
    async function prepare() {
      const target = shared
        ? workspace
        : personalSpaceResultSchema.parse(
            await api(
              "/api/v1/personal-space",
              { expectedActorId: actor },
              signal,
            ),
          ).id;
      const path = "/api/v1/workspaces/" + target + "/diary";
      // Check just the destination, context setting and this note, not a page of unrelated notes.
      const data = diaryPageSchema.parse(
        await api(path + "?entry=" + id, undefined, signal),
      );
      if (!data.canWrite) throw new Error("WORKSPACE_ACCESS_DENIED");
      if (!signal.aborted)
        setDestination({
          path,
          shared,
          version: data.version,
          linked: data.linked,
        });
    }
    void prepare().catch((cause) => {
      if (!signal.aborted) setError(errorText(cause));
    });
    return () => controller.abort();
  }, [actor, workspace, shared, reload, id]);

  async function save() {
    if (
      !destination ||
      submit.current ||
      unavailable ||
      !body.trim() ||
      (shared && !canContribute)
    )
      return;
    const controller = new AbortController();
    submit.current = controller;
    setSaving(true);
    setError("");
    try {
      const receipt = diaryReceiptSchema.parse(
        await api(
          destination.path,
          {
            action: "create",
            expectedActorId: actor,
            id,
            body: body.trim(),
            sourceMessage: { workspaceId: workspace, messageId },
            expectedVersion: destination.version,
          },
          controller.signal,
        ),
      );
      if (receipt.id !== id) throw new Error("INVALID_RECEIPT");
      if (!controller.signal.aborted)
        close(
          shared
            ? t("Nota salvata nel diario dello spazio.")
            : t("Nota salvata nel diario personale."),
          shared ? id : undefined,
        );
    } catch (cause) {
      if (controller.signal.aborted) return;
      const code = cause instanceof Error ? cause.message : "";
      if (code === "STATE_STALE") {
        setDestination(undefined);
        setUncertain(false);
        setError(
          t(
            "Le impostazioni del diario sono cambiate. Ricontrollale prima di salvare.",
          ),
        );
        setReload((count) => count + 1);
      } else if (code === "MESSAGE_NOT_FOUND") {
        setUncertain(false);
        setUnavailable(true);
        setError(t("Il messaggio originale non è più disponibile."));
      } else if (
        [
          "WORKSPACE_ACCESS_DENIED",
          "AUTH_CONTEXT_CHANGED",
          "AUTHENTICATION_REQUIRED",
        ].includes(code)
      ) {
        setError(errorText(cause));
      } else {
        // Never allow an ambiguous receipt to turn into a second save in a different diary.
        setUncertain(true);
        setError(t("Salvataggio da verificare. Riprova con la stessa nota."));
      }
    } finally {
      submit.current = null;
      if (!controller.signal.aborted) setSaving(false);
    }
  }

  function cancel() {
    if (submit.current) return;
    if (
      uncertain &&
      !window.confirm(
        t(
          "La nota potrebbe essere già salvata. Se esci, controlla il Diario prima di crearla di nuovo.",
        ),
      )
    )
      return;
    close();
  }

  return (
    <dialog
      ref={dialog}
      className={styles.capture}
      aria-labelledby={title}
      onCancel={(event) => {
        event.preventDefault();
        cancel();
      }}
    >
      <h2 id={title} tabIndex={-1}>
        <WorkspaceIcon name="diary" /> {t("Salva nel Diario")}
      </h2>
      <p>
        {t(
          "La nota conterrà un collegamento al messaggio. Il testo originale resta in chat.",
        )}
      </p>
      <label>
        {t("Dove salvare la nota")}
        <select
          value={shared ? "space" : "personal"}
          disabled={saving || uncertain || unavailable}
          onChange={(event) => {
            setDestination(undefined);
            setError("");
            setShared(event.target.value === "space");
          }}
        >
          <option value="personal">{t("Diario personale")}</option>
          {(canContribute || shared) && (
            <option value="space" disabled={!canContribute}>
              {t("Diario dello spazio")}
            </option>
          )}
        </select>
      </label>
      <p role="status">
        {shared
          ? t("Tutti in «{0}» potranno leggere la nota.", name)
          : t("La nota è visibile solo a te.")}{" "}
        {destination?.linked &&
          t(
            "Questo diario è collegato. L’assistente potrà consultare anche la tua nota.",
          )}
      </p>
      <label>
        {t("Testo della nota")}
        <textarea
          dir="auto"
          rows={3}
          maxLength={2000}
          value={body}
          readOnly={saving || uncertain || unavailable}
          onChange={(event) => setBody(event.target.value)}
        />
      </label>
      {error && <p role="alert">{error}</p>}
      <div className={styles.actions}>
        <button
          type="button"
          className="quiet"
          disabled={saving}
          onClick={cancel}
        >
          {t("Annulla")}
        </button>
        {!destination && error ? (
          <button
            type="button"
            onClick={() => {
              setError("");
              setReload((count) => count + 1);
            }}
          >
            {t("Riprova")}
          </button>
        ) : (
          <button
            type="button"
            disabled={
              !destination ||
              !body.trim() ||
              saving ||
              unavailable ||
              (shared && !canContribute)
            }
            onClick={() => void save()}
          >
            {uncertain ? t("Riprova") : t("Salva nota")}
          </button>
        )}
      </div>
    </dialog>
  );
}
