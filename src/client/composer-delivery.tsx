"use client";

import { useId, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import type { AssistantSettings } from "../contracts/assistant-settings";
import { connectionUsage } from "../shared/connection-name";
import { useUiLanguage } from "./ui-language";
import { EmmeMessageMark } from "./brand-signature";
import { useComposerPopup } from "./chat-composer-interaction";
import { DismissButton } from "./dismiss-button";
import { WorkspaceIcon } from "./workspace-icon";
import styles from "./assistant-settings.module.css";

export function ComposerDelivery({
  settings,
  readFailed,
  selected,
  selectionDisabled,
  groupDisabled,
  select,
  sending,
  feedback,
  disabled,
  configure,
}: {
  settings?: AssistantSettings;
  readFailed: boolean;
  selected: boolean;
  selectionDisabled: boolean;
  groupDisabled: boolean;
  select: (ask: boolean) => void;
  sending: boolean;
  feedback: boolean;
  disabled: boolean;
  configure: () => void;
}) {
  const { t } = useUiLanguage();
  const connection = settings?.connections.find(
    (c) => c.id === settings.connectionId,
  );
  const ask = t("Coinvolgi {0}", settings?.displayName ?? "Emme");
  const choose = t("Scegli come inviare");
  const label = sending
    ? t("Invio…")
    : feedback
      ? t("Salva feedback")
      : selected
        ? ask
        : t("Invia");
  const { menuId, trigger, menu, open, setOpen, restoreFocus } =
    useComposerPopup();
  const [showNotice, setShowNotice] = useState(false);
  const notice = readFailed
    ? t("Verifica connessione AI")
    : settings?.needsReconfirmation
      ? t("AI da confermare")
      : settings && !connection?.configured
        ? t("AI da collegare")
        : "";
  useLayoutEffect(() => {
    const list = menu.current;
    if (!list) return;
    // Keep an open software keyboard. Keyboard navigation starts from the trigger.
    if (
      document.activeElement instanceof HTMLTextAreaElement &&
      window.matchMedia("(pointer: coarse)").matches
    )
      return;
    const active =
      list.querySelector<HTMLButtonElement>(
        'button[aria-checked="true"]:enabled',
      ) ?? list.querySelector<HTMLButtonElement>("button:enabled");
    active?.focus({ preventScroll: true });
  }, [open, menu]);
  function pick(involve: boolean) {
    setOpen(false);
    select(involve);
  }
  return (
    <div
      className="composer-delivery"
      data-involve={selected || undefined}
      data-unconfigured={notice ? true : undefined}
    >
      <button type="submit" data-primary-send disabled={disabled} title={label}>
        {!feedback && (
          <span className="delivery-mark">
            <EmmeMessageMark />
          </span>
        )}
        <span key={label} className="delivery-label">
          {label}
        </span>
      </button>
      {!feedback && (
        <button
          type="button"
          ref={trigger}
          aria-haspopup="menu"
          aria-label={choose}
          title={choose}
          aria-expanded={open}
          aria-controls={open ? menuId : undefined}
          disabled={selectionDisabled}
          onClick={() => setOpen(!open)}
          onKeyDown={(event) => {
            if (event.key === "ArrowDown" || event.key === "ArrowUp") {
              event.preventDefault();
              setOpen(true);
            }
          }}
        >
          <svg
            viewBox="0 0 18 18"
            width="17"
            height="17"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.7"
            strokeLinecap="round"
            strokeLinejoin="round"
            aria-hidden="true"
          >
            <path d="M4 6.8 9 11.6 14 6.8" />
          </svg>
        </button>
      )}
      {open && !feedback && (
        <div
          role="menu"
          ref={menu}
          id={menuId}
          aria-label={choose}
          onKeyDown={(event) => {
            const items = Array.from(
              event.currentTarget.querySelectorAll<HTMLButtonElement>(
                "button:enabled",
              ),
            );
            const current = items.findIndex(
              (item) => item === document.activeElement,
            );
            const next = {
              ArrowUp: current - 1,
              ArrowDown: current + 1,
              Home: 0,
              End: items.length - 1,
            }[event.key];
            if (next === undefined || !items.length) return;
            event.preventDefault();
            items[(next + items.length) % items.length]?.focus({
              preventScroll: true,
            });
          }}
        >
          <button
            type="button"
            role="menuitemradio"
            aria-checked={!selected}
            tabIndex={-1}
            disabled={selectionDisabled || groupDisabled}
            onClick={() => pick(false)}
          >
            <svg
              viewBox="0 0 24 24"
              width="21"
              height="21"
              fill="none"
              stroke="currentColor"
              strokeWidth="1.8"
              strokeLinecap="round"
              strokeLinejoin="round"
              aria-hidden="true"
            >
              <path d="M12 20V4m-7 7 7-7 7 7" />
            </svg>
            <span>{t("Invia")}</span>
            {!selected && <WorkspaceIcon name="check" size={16} />}
          </button>
          {notice ? (
            <button
              type="button"
              role="menuitem"
              tabIndex={-1}
              data-connection-notice
              aria-haspopup="dialog"
              disabled={selectionDisabled}
              onClick={() => {
                setOpen(false);
                setShowNotice(true);
              }}
            >
              <WorkspaceIcon name="link" />
              <span>{notice}</span>
            </button>
          ) : (
            <button
              type="button"
              role="menuitemradio"
              aria-checked={selected}
              tabIndex={-1}
              title={
                connection ? ask + " · " + connectionUsage(connection, t) : ask
              }
              disabled={!settings || selectionDisabled}
              onClick={() => pick(true)}
            >
              <EmmeMessageMark />
              <span>{ask}</span>
              {selected && <WorkspaceIcon name="check" size={16} />}
            </button>
          )}
        </div>
      )}
      {showNotice && notice && (
        <ConnectionNotice
          settings={settings}
          readFailed={readFailed}
          title={notice}
          configure={configure}
          dismiss={() => {
            setShowNotice(false);
            restoreFocus();
          }}
        />
      )}
    </div>
  );
}

function ConnectionNotice({
  settings,
  readFailed,
  title,
  configure,
  dismiss: onDismiss,
}: {
  settings?: AssistantSettings;
  readFailed: boolean;
  title: string;
  configure: () => void;
  dismiss: () => void;
}) {
  const { t } = useUiLanguage();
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
  const titleId = useId();
  const dialog = useRef<HTMLDialogElement>(null);
  useLayoutEffect(() => {
    const el = dialog.current;
    if (!el) return;
    el.showModal();
    return () => el.close();
  }, []);
  function dismiss() {
    // The form is inert until the native dialog closes.
    dialog.current?.close();
    onDismiss();
  }
  return createPortal(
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
        <DismissButton onClick={dismiss} />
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
  );
}
