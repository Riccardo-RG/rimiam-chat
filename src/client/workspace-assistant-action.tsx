"use client";

import { useId, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import type { AssistantSettings } from "../contracts/assistant-settings";
import { connectionUsage } from "../shared/connection-name";
import { useUiLanguage } from "./ui-language";
import { WorkspaceIcon } from "./workspace-icon";
import styles from "./assistant-settings.module.css";

export function WorkspaceAssistantAction({
  settings,
  readFailed,
  sendDisabled,
  busy,
  configure,
}: {
  settings?: AssistantSettings;
  readFailed: boolean;
  sendDisabled: boolean;
  busy: boolean;
  configure: () => void;
}) {
  const { t } = useUiLanguage();
  const connection = settings?.connections.find(
    (c) => c.id === settings.connectionId,
  );
  const ask = t("Chiedi a {0}", settings?.displayName ?? "Emme");
  const notice = readFailed
    ? t("Verifica connessione AI")
    : settings?.needsReconfirmation
      ? t("AI da confermare")
      : settings && !connection?.configured
        ? t("AI da collegare")
        : "";
  if (!notice) {
    return (
      <button
        type="submit"
        className="quiet ask-miriam composer-ask"
        data-target="miriam"
        title={connection ? ask + " · " + connectionUsage(connection, t) : ask}
        disabled={busy || !settings || sendDisabled}
      >
        <WorkspaceIcon name="spark" />
        <span>{ask}</span>
      </button>
    );
  }
  const canChoose =
    settings?.canManage && settings.connections.some((c) => c.configured);
  const action =
    canChoose && !settings?.needsReconfirmation
      ? t("Scegli modello o agente")
      : t("Apri impostazioni dello spazio");
  const reason = readFailed
    ? t(
        "Puoi scrivere al gruppo. Apri le impostazioni per verificare la connessione AI.",
      )
    : settings?.needsReconfirmation
      ? t(
          "La destinazione dell’AI è cambiata. Chi ha creato lo spazio deve confermarla. Nel frattempo puoi scrivere al gruppo.",
        )
      : settings?.canManage && !canChoose
        ? t(
            "Puoi già scrivere al gruppo. Per attivare l’AI, chi gestisce RIMIAM deve prima abilitare un modello o un agente.",
          )
        : settings?.canManage
          ? t(
              "La chat funziona anche senza AI. Per usarla, scegli un modello o un agente per questo spazio.",
            )
          : t(
              "La chat funziona anche senza AI. Solo chi ha creato lo spazio può collegare un modello o un agente.",
            );
  return (
    <ConnectionNotice
      title={notice}
      reason={reason}
      action={action}
      busy={busy}
      configure={configure}
    />
  );
}

function ConnectionNotice({
  title,
  reason,
  action,
  busy,
  configure,
}: {
  title: string;
  reason: string;
  action: string;
  busy: boolean;
  configure: () => void;
}) {
  const { t } = useUiLanguage();
  const titleId = useId();
  const [open, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const dialog = useRef<HTMLDialogElement>(null);
  useLayoutEffect(() => {
    const el = dialog.current;
    if (!open || !el) return;
    el.showModal();
    return () => el.close();
  }, [open]);
  const dismiss = () => {
    dialog.current?.close();
    setOpen(false);
    const button = trigger.current;
    const target = button?.getClientRects().length
      ? button
      : button?.form?.querySelector("textarea");
    target?.focus({ preventScroll: true });
  };
  return (
    <>
      <button
        ref={trigger}
        type="button"
        className="quiet composer-ask"
        data-connection-notice
        aria-haspopup="dialog"
        disabled={busy}
        onClick={() => setOpen(true)}
      >
        <WorkspaceIcon name="link" />
        <span>{title}</span>
      </button>
      {open &&
        createPortal(
          <dialog
            ref={dialog}
            className={styles.dialog}
            aria-labelledby={titleId}
            aria-describedby={titleId + "-reason"}
            onCancel={(event) => {
              event.preventDefault();
              dismiss();
            }}
            onClick={(event) => {
              if (event.target !== event.currentTarget) return;
              const { left, right, top, bottom } =
                event.currentTarget.getBoundingClientRect();
              if (
                event.clientX < left ||
                event.clientX > right ||
                event.clientY < top ||
                event.clientY > bottom
              )
                dismiss();
            }}
          >
            <header className={styles.header}>
              <h2 id={titleId}>{title}</h2>
              <button
                type="button"
                className="quiet dialog-close"
                onClick={dismiss}
              >
                {t("Chiudi ")}
                <WorkspaceIcon name="close" />
              </button>
            </header>
            <div className={styles.body}>
              <p className={styles.noticeReason} id={titleId + "-reason"}>
                {reason}
              </p>
              <button
                type="button"
                onClick={() => {
                  dismiss();
                  configure();
                }}
              >
                {action}
              </button>
            </div>
          </dialog>,
          document.body,
        )}
    </>
  );
}
