"use client";

import { useId, useLayoutEffect, useRef, useState } from "react";
import { errorText } from "./api";
import { useUiLanguage } from "./ui-language";
import styles from "./message-deletion-dialog.module.css";

export type MessageDeletionTarget = { messageId: string; hasFiles: boolean };

export function MessageDeletionDialog({
  target,
  name,
  direct = false,
  remove,
  close,
}: {
  target: MessageDeletionTarget;
  name: string;
  direct?: boolean;
  remove: () => Promise<void>;
  close: () => void;
}) {
  const { t } = useUiLanguage();
  const dialog = useRef<HTMLDialogElement>(null);
  const cancel = useRef<HTMLButtonElement>(null);
  const submitting = useRef(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const id = useId();
  useLayoutEffect(() => {
    const element = dialog.current;
    if (!element) return;
    element.showModal();
    cancel.current?.focus({ preventScroll: true });
    return () => element.close();
  }, []);
  function dismiss() {
    if (submitting.current) return;
    dialog.current?.close();
    close();
  }

  async function submit() {
    if (submitting.current) return;
    submitting.current = true;
    setBusy(true);
    setError("");
    const row = document.getElementById("source-" + target.messageId);
    const timeline = row?.closest<HTMLElement>("[data-message-timeline]");
    const offset =
      row && timeline
        ? Math.max(
            0,
            row.getBoundingClientRect().top -
              timeline.getBoundingClientRect().top,
          )
        : 0;
    try {
      await remove();
      if (!dialog.current?.open) return;
      dialog.current.close();
      close();
      requestAnimationFrame(() => {
        const tombstone = document.getElementById("source-" + target.messageId);
        if (timeline && tombstone && timeline.contains(tombstone)) {
          timeline.scrollTop +=
            tombstone.getBoundingClientRect().top -
            timeline.getBoundingClientRect().top -
            offset;
          tombstone.focus({ preventScroll: true });
        }
      });
    } catch (failure) {
      if (!dialog.current?.open) return;
      setError(
        failure instanceof Error &&
          [
            "MESSAGE_DELETE_DENIED",
            "MESSAGE_DELETED",
            "DIRECT_CHAT_NOT_FOUND",
          ].includes(failure.message)
          ? errorText(failure)
          : t(
              "Impossibile verificare l’eliminazione. Controlla la chat e riprova.",
            ),
      );
    } finally {
      submitting.current = false;
      setBusy(false);
    }
  }
  return (
    <dialog
      ref={dialog}
      className={styles.dialog}
      aria-labelledby={id}
      aria-describedby={id + "-detail"}
      onCancel={(event) => {
        event.preventDefault();
        dismiss();
      }}
    >
      <h2 id={id}>{t("Eliminare questo messaggio?")}</h2>
      <p id={id + "-detail"}>
        {direct
          ? t(
              "Il messaggio verrà eliminato per entrambi nella chat con {0}.",
              name,
            )
          : t(
              "Il messaggio verrà eliminato per tutti nello spazio «{0}».",
              name,
            )}{" "}
        {t(
          "Al suo posto comparirà “Messaggio eliminato”, anche nelle citazioni.",
        )}
        {target.hasFiles && (
          <>
            {" "}
            {t("Gli allegati condivisi da questo messaggio verranno ritirati.")}
          </>
        )}
      </p>
      {error && <p role="alert">{error}</p>}
      <div className={styles.actions}>
        <button
          type="button"
          ref={cancel}
          className="quiet"
          disabled={busy}
          onClick={dismiss}
        >
          {t("Annulla")}
        </button>
        <button
          type="button"
          className={styles.confirm}
          disabled={busy}
          aria-busy={busy}
          onClick={() => void submit()}
        >
          {t("Elimina per tutti")}
        </button>
      </div>
    </dialog>
  );
}
