"use client";

import {
  useEffect,
  useRef,
  useLayoutEffect,
  useId,
  useState,
  type MouseEvent as ReactMouseEvent,
  type RefObject,
} from "react";

export function useComposerInteraction(ref: RefObject<HTMLElement | null>) {
  const [editing, setEditing] = useState(false);
  useEffect(() => {
    if (!editing) return;
    const viewport = window.visualViewport;
    let shortest = viewport?.height ?? 0;
    let width = viewport?.width;
    let touchingControl = false;
    let outsideTouchAction: Element | null = null;
    let keyboardTap:
      { button: HTMLButtonElement; x: number; y: number } | undefined;
    function pointerStart(event: PointerEvent) {
      const button =
        event.target instanceof Element
          ? event.target.closest("button:enabled")
          : null;
      touchingControl = !!button && !!ref.current?.contains(button);
      outsideTouchAction =
        event.pointerType === "touch" &&
        event.isPrimary &&
        document.activeElement instanceof HTMLTextAreaElement &&
        ref.current?.contains(document.activeElement) &&
        event.target instanceof Element &&
        !ref.current?.contains(event.target)
          ? event.target.closest("button:enabled, a[href], summary")
          : null;
      keyboardTap =
        touchingControl &&
        button instanceof HTMLButtonElement &&
        event.pointerType === "touch" &&
        event.isPrimary &&
        document.activeElement instanceof HTMLTextAreaElement &&
        ref.current?.contains(document.activeElement)
          ? { button, x: event.clientX, y: event.clientY }
          : undefined;
    }
    function pointerEnd() {
      touchingControl = false;
      outsideTouchAction = null;
      keyboardTap = undefined;
    }
    function finishKeyboardTap(event: TouchEvent) {
      const tap = keyboardTap;
      keyboardTap = undefined;
      const touch = event.changedTouches[0];
      if (
        !tap ||
        !touch ||
        event.touches.length ||
        event.changedTouches.length !== 1 ||
        !event.cancelable ||
        document.activeElement !== document.body ||
        Math.hypot(touch.clientX - tap.x, touch.clientY - tap.y) > 10 ||
        !tap.button.isConnected ||
        tap.button.disabled ||
        !(event.target instanceof Node && tap.button.contains(event.target))
      )
        return;
      // When a software keyboard blurs the field, WebKit can retarget the later
      // synthesized click to <main>. Complete this same tap inside its original
      // user gesture, and suppress only the browser's replacement click.
      event.preventDefault();
      tap.button.click();
      pointerEnd();
    }
    function keyboardResized() {
      if (!viewport || viewport.scale !== 1) return;
      if (width !== viewport.width) {
        shortest = viewport.height;
        width = viewport.width;
      } else {
        // The native keyboard's Done key returns focus to the page without a DOM click.
        const keyboardClosed = viewport.height - shortest > 100;
        if (
          keyboardClosed &&
          !touchingControl &&
          document.activeElement === document.body
        )
          setEditing(false);
        shortest = keyboardClosed
          ? viewport.height
          : Math.min(shortest, viewport.height);
      }
    }
    function leave(event: Event) {
      const target = event.target;
      if (!(target instanceof Node) || ref.current?.contains(target)) return;
      // WebKit can focus the page or an ancestor of the tapped action before
      // click, even when rotation already blurred the keyboard. Collapsing
      // the dock then would move the button away from the finger.
      if (
        event.type === "focusin" &&
        (target === document.body ||
          (touchingControl && ref.current && target.contains(ref.current)) ||
          (outsideTouchAction && target.contains(outsideTouchAction)))
      )
        return;
      setEditing(false);
    }
    viewport?.addEventListener("resize", keyboardResized);
    document.addEventListener("pointerdown", pointerStart, true);
    document.addEventListener("pointercancel", pointerEnd, true);
    document.addEventListener("keydown", pointerEnd, true);
    document.addEventListener("touchend", finishKeyboardTap, {
      capture: true,
      passive: false,
    });
    document.addEventListener("click", pointerEnd, true);
    document.addEventListener("focusin", leave, true);
    document.addEventListener("click", leave, true);
    return () => {
      viewport?.removeEventListener("resize", keyboardResized);
      document.removeEventListener("pointerdown", pointerStart, true);
      document.removeEventListener("pointercancel", pointerEnd, true);
      document.removeEventListener("keydown", pointerEnd, true);
      document.removeEventListener("touchend", finishKeyboardTap, true);
      document.removeEventListener("click", pointerEnd, true);
      document.removeEventListener("focusin", leave, true);
      document.removeEventListener("click", leave, true);
    };
  }, [editing, ref]);
  return {
    "data-compose-surface": "",
    "data-editing": editing || undefined,
    onFocusCapture: () => setEditing(true),
    // WebKit can restore a focused textarea silently after a modal closes.
    onInputCapture: () => {
      if (ref.current?.contains(document.activeElement)) setEditing(true);
    },
    onMouseDown(event: ReactMouseEvent<HTMLElement>) {
      if (
        event.button === 0 &&
        document.activeElement instanceof HTMLTextAreaElement &&
        event.currentTarget.contains(document.activeElement) &&
        event.target instanceof Element &&
        !event.target.closest("dialog") &&
        event.target.closest("button:enabled")
      )
        // Only suppress the mouse default that moves focus. Leave the native
        // touch/pointer sequence intact for submit, file pickers and media.
        event.preventDefault();
    },
  };
}

// Both popups live inside the composer so a touch never dismisses its own controls.
export function useComposerPopup() {
  const menuId = useId();
  const trigger = useRef<HTMLButtonElement>(null);
  const menu = useRef<HTMLDivElement>(null);
  const [open, setOpen] = useState(false);
  function restoreFocus() {
    const button = trigger.current;
    const target = button?.getClientRects().length
      ? button
      : button?.form?.querySelector("textarea");
    target?.focus({ preventScroll: true });
  }
  useLayoutEffect(() => {
    if (!open) return;
    const button = trigger.current;
    // On rotation the tools move into the row and their trigger disappears.
    // Release the dismiss-only send handler when its popup is no longer visible.
    const visibility = new ResizeObserver(() => {
      if (!button?.getClientRects().length) setOpen(false);
    });
    if (button) visibility.observe(button);
    const submit = button?.form?.querySelector<HTMLButtonElement>(
      "[data-primary-send]",
    );
    let tappingSend = false;
    function dismissOutside(event: Event) {
      const target = event.target;
      if (!(target instanceof Node)) return;
      if (event.type === "pointerdown") {
        tappingSend = Boolean(
          submit && !submit.disabled && submit.contains(target),
        );
      }
      if (tappingSend && submit?.contains(target)) return;
      if (event.type === "focusin" && target === document.body) return;
      if (!menu.current?.contains(target) && !trigger.current?.contains(target))
        setOpen(false);
    }
    // A tap on the primary action dismisses an open popup. Only a new tap can send.
    function closeWithoutSending(event: Event) {
      if (button?.getClientRects().length) event.preventDefault();
      setOpen(false);
    }
    function escape(event: KeyboardEvent) {
      if (event.key !== "Escape") return;
      event.preventDefault();
      event.stopPropagation();
      setOpen(false);
      restoreFocus();
    }
    submit?.addEventListener("click", closeWithoutSending);
    document.addEventListener("input", dismissOutside, true);
    document.addEventListener("pointerdown", dismissOutside, true);
    document.addEventListener("focusin", dismissOutside, true);
    document.addEventListener("keydown", escape, true);
    return () => {
      visibility.disconnect();
      submit?.removeEventListener("click", closeWithoutSending);
      document.removeEventListener("input", dismissOutside, true);
      document.removeEventListener("pointerdown", dismissOutside, true);
      document.removeEventListener("focusin", dismissOutside, true);
      document.removeEventListener("keydown", escape, true);
    };
  }, [open]);
  return { menuId, trigger, menu, open, setOpen, restoreFocus };
}
