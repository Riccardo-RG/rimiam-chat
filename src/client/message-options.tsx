"use client";

import { useLayoutEffect, useRef, useState, type ReactNode } from "react";
import { useUiLanguage } from "./ui-language";
import { WorkspaceIcon } from "./workspace-icon";
import styles from "./message-options.module.css";

/** Keep the controls in their message's tab order. The top layer lets them
 * float above a short, scrolling timeline without moving the reading position. */
export function MessageOptions({
  sequence,
  children,
}: {
  sequence: number;
  children: ReactNode;
}) {
  const { t } = useUiLanguage();
  const trigger = useRef<HTMLElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const keyboardOpen = useRef(false);
  const [open, setOpen] = useState(false);
  const label = t("Opzioni del messaggio {0}", String(sequence));

  useLayoutEffect(() => {
    const button = trigger.current;
    const menu = panel.current;
    const root = button?.closest("details");
    if (!open || !button || !menu || !root?.open) return;
    const timeline = root.closest("[data-message-timeline]");
    const message = root.closest("[data-chat-message]");
    const viewport = window.visualViewport;
    const position = () => {
      const bounds = button.getBoundingClientRect();
      const view = timeline?.getBoundingClientRect();
      if (view && (bounds.bottom <= view.top || bounds.top >= view.bottom)) {
        root.open = false;
        return;
      }
      const gap = 8;
      const top = viewport?.offsetTop ?? 0;
      const left = viewport?.offsetLeft ?? 0;
      const height = viewport?.height ?? window.innerHeight;
      const width = viewport?.width ?? window.innerWidth;
      menu.style.maxHeight = `${height - 2 * gap}px`;
      menu.style.maxWidth = `${width - 2 * gap - bounds.width - gap}px`;
      const right = left + width - gap;
      const bottom = top + height - gap;
      const above = bounds.top - gap - menu.offsetHeight;
      const below =
        (message?.getBoundingClientRect().bottom ?? bounds.bottom) + gap;
      // Keep the selected text readable. Use the space beside the trigger
      // only when the screen is too short to fit the actions above or below.
      let x = Math.min(bounds.right, right) - menu.offsetWidth;
      let y = above;
      if (above < top + gap) {
        if (below + menu.offsetHeight <= bottom) y = below;
        else {
          x = bounds.left - gap - menu.offsetWidth;
          y = Math.min(bounds.top, bottom - menu.offsetHeight);
        }
      }
      menu.style.left = `${Math.max(left + gap, x)}px`;
      menu.style.top = `${Math.max(top + gap, y)}px`;
    };
    const outside = (event: Event) => {
      const target = event.target;
      // WebKit can focus the enclosing article on mousedown before the
      // button receives its click. Pointerdown already handles outside taps.
      if (event.type === "focusin" && target === message) return;
      // Diary and deletion dialogs restore focus to the originating action.
      if (
        target instanceof Element &&
        !root.contains(target) &&
        !target.closest("dialog:modal")
      )
        root.open = false;
    };
    const escape = (event: KeyboardEvent) => {
      if (event.key !== "Escape" || document.querySelector("dialog:modal"))
        return;
      event.preventDefault();
      event.stopPropagation();
      root.open = false;
      button.focus({ preventScroll: true });
    };
    const dismissOnWheel = (event: Event) => {
      if (event.target instanceof Node && !menu.contains(event.target))
        root.open = false;
    };
    const observer = new ResizeObserver(position);
    // Older browsers fall back to the same actions inline in the disclosure.
    if (typeof menu.showPopover === "function") {
      menu.showPopover();
      position();
      observer.observe(menu);
      timeline?.addEventListener("scroll", position);
      timeline?.addEventListener("wheel", dismissOnWheel, { passive: true });
      viewport?.addEventListener("resize", position);
      viewport?.addEventListener("scroll", position);
      window.addEventListener("resize", position);
    }
    if (keyboardOpen.current)
      menu
        .querySelector<HTMLElement>("button:enabled, summary")
        ?.focus({ preventScroll: true });
    document.addEventListener("pointerdown", outside, true);
    document.addEventListener("focusin", outside, true);
    document.addEventListener("keydown", escape, true);
    return () => {
      observer.disconnect();
      timeline?.removeEventListener("scroll", position);
      timeline?.removeEventListener("wheel", dismissOnWheel);
      viewport?.removeEventListener("resize", position);
      viewport?.removeEventListener("scroll", position);
      window.removeEventListener("resize", position);
      document.removeEventListener("pointerdown", outside, true);
      document.removeEventListener("focusin", outside, true);
      document.removeEventListener("keydown", escape, true);
      if (menu.isConnected && typeof menu.hidePopover === "function")
        menu.hidePopover();
    };
  }, [open]);
  return (
    <details
      className="message-details"
      onToggle={(event) => {
        if (event.target === event.currentTarget)
          setOpen(event.currentTarget.open);
      }}
    >
      <summary
        ref={trigger}
        aria-label={label}
        title={t("Opzioni del messaggio")}
        onClick={(event) => {
          // :focus-visible may still be set after closing with Escape.
          keyboardOpen.current = event.detail === 0;
        }}
      >
        <WorkspaceIcon name="more" />
      </summary>
      <div
        ref={panel}
        popover="manual"
        className={styles.actions}
        onClick={(event) => {
          if (
            event.target instanceof Element &&
            event.target.closest("[data-leave-message]")
          ) {
            const details = event.currentTarget.closest("details");
            if (details) details.open = false;
          }
        }}
      >
        {children}
      </div>
    </details>
  );
}

export function MessageProvenance({ children }: { children: ReactNode }) {
  const { t } = useUiLanguage();
  return (
    <details className={styles.provenance}>
      <summary>
        <WorkspaceIcon name="history" />
        {t("Dettagli e origine")}
        <WorkspaceIcon name="chevron" />
      </summary>
      <div>{children}</div>
    </details>
  );
}

export function ReplyMark() {
  return (
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.85"
      strokeLinejoin="round"
      strokeLinecap="round"
      aria-hidden="true"
    >
      <path d="M9 5 3 11l6 6M4 11h9c5 0 8 3 8 8" />
    </svg>
  );
}

export function RemoveMark() {
  return (
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.8"
      strokeLinejoin="round"
      strokeLinecap="round"
      aria-hidden="true"
    >
      <path d="M4 6h16M9 6V3h6v3m-9 3 .9 10a2 2 0 0 0 2 2h6.2a2 2 0 0 0 2-2L18 9m-8 1 .4 7m3.6-7-.4 7" />
    </svg>
  );
}
