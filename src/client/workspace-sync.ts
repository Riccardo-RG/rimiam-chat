"use client";

import { useEffect, useRef, useState } from "react";

export type WorkspaceConnection =
  "loading" | "live" | "reconnecting" | "offline" | "failed";

/** Read-only synchronization. It never retries commands or interprets worker health. */
export function connectWorkspace(
  workspace: string,
  read: (signal: AbortSignal) => Promise<void>,
  changed: (state: WorkspaceConnection) => void,
  revision?: { readonly current: number },
) {
  let controller = new AbortController();
  const path = `/api/workspaces/${workspace}/events`;
  let events = new EventSource(path);
  let terminal = false;
  let loaded = false;
  let failed = false;
  let running = false;
  let pending: "refresh" | number | undefined;
  let closed = false;
  let disconnected = false;
  let outageChecked = false;
  let terminalChecked = false;
  let wasBackgrounded = document.visibilityState === "hidden";
  let recoveryTimer: ReturnType<typeof setTimeout> | undefined;
  let retryDelay = 2000;
  let previous: WorkspaceConnection | undefined;

  function cancelRecovery() {
    clearTimeout(recoveryTimer);
    recoveryTimer = undefined;
  }

  function scheduleRecovery() {
    if (
      closed ||
      recoveryTimer !== undefined ||
      !navigator.onLine ||
      document.visibilityState !== "visible"
    )
      return;
    recoveryTimer = setTimeout(() => {
      recoveryTimer = undefined;
      if (!closed && navigator.onLine && document.visibilityState === "visible")
        void retry();
    }, retryDelay);
    retryDelay = Math.min(30_000, retryDelay * 2);
  }

  function publish() {
    if (closed) return;
    // An offline cycle can leave the stream OPEN without another open event.
    // Use its actual state rather than a separate connectivity-event flag.
    const state: WorkspaceConnection = !navigator.onLine
      ? "offline"
      : failed || terminal
        ? "failed"
        : loaded && events.readyState === EventSource.OPEN
          ? "live"
          : loaded
            ? "reconnecting"
            : "loading";
    if (state !== previous) {
      previous = state;
      changed(state);
    }
  }

  async function refresh(required: "refresh" | number = "refresh") {
    if (closed || wasBackgrounded) return;
    if (!navigator.onLine) {
      publish();
      return;
    }
    if (
      typeof required === "number" &&
      revision &&
      loaded &&
      !failed &&
      revision.current >= required
    )
      return;
    if (running) {
      // Many revision hints during one read need only one subsequent read.
      pending =
        required === "refresh" || pending === "refresh"
          ? "refresh"
          : Math.max(required, pending ?? -1);
      return;
    }
    running = true;
    const signal = controller.signal;
    try {
      await read(signal);
      if (signal.aborted) return;
      loaded = true;
      failed = false;
      if (terminal) scheduleRecovery();
      else {
        cancelRecovery();
        if (events.readyState === EventSource.OPEN) retryDelay = 2000;
      }
    } catch (error) {
      if (signal.aborted) return;
      failed = true;
      if (
        error instanceof Error &&
        [
          "NETWORK_UNAVAILABLE",
          "SERVICE_UNAVAILABLE",
          "REQUEST_RATE_LIMITED",
        ].includes(error.message)
      )
        scheduleRecovery();
      else cancelRecovery();
    } finally {
      // A read from before suspension can settle after the replacement read.
      if (!signal.aborted) {
        running = false;
        publish();
        if (pending !== undefined && !closed) {
          const next = pending;
          pending = undefined;
          void refresh(next);
        }
      }
    }
  }

  function disconnect() {
    if (disconnected) return;
    disconnected = true;
    events.onopen = null;
    events.onmessage = null;
    events.onerror = null;
    events.close();
  }
  function interruptRead() {
    controller.abort();
    controller = new AbortController();
    pending = undefined;
    running = false;
    cancelRecovery();
  }

  function attach(source: EventSource) {
    disconnected = false;
    const active = () => !closed && !disconnected && events === source;
    source.onopen = () => {
      if (!active()) return;
      const reconnecting = outageChecked || failed;
      terminal = false;
      outageChecked = false;
      terminalChecked = false;
      publish();
      // The Web stream always emits its current revision immediately. The
      // opening read already covers it unless the workspace changed meanwhile.
      if (reconnecting || !revision) void refresh();
    };
    source.onmessage = (event) => {
      if (!active()) return;
      const id = event?.lastEventId;
      const required = id && /^\d+$/.test(id) ? Number(id) : NaN;
      void refresh(Number.isSafeInteger(required) ? required : "refresh");
    };
    source.onerror = () => {
      if (!active()) return;
      terminal = source.readyState === EventSource.CLOSED;
      publish();
      // Revalidate access once per outage and once more if reconnection becomes
      // terminal. EventSource owns backoff; repeated errors must not flood reads.
      if (!outageChecked || (terminal && !terminalChecked)) {
        outageChecked = true;
        if (terminal) terminalChecked = true;
        void refresh();
      }
    };
  }

  function retry(resumed = false) {
    if (closed || wasBackgrounded) return Promise.resolve();
    if (resumed) {
      // After mobile suspension even an OPEN stream or a pending fetch can
      // belong to the old network connection. Start a fresh read generation.
      interruptRead();
      loaded = false;
    }
    if (
      navigator.onLine &&
      (resumed || events.readyState === EventSource.CLOSED)
    ) {
      disconnect();
      events = new EventSource(path);
      terminal = false;
      outageChecked = false;
      terminalChecked = false;
      attach(events);
    }
    publish();
    return refresh();
  }

  const online = () => {
    if (wasBackgrounded && document.visibilityState === "visible") foreground();
    else void retry();
  };
  const offline = () => {
    interruptRead();
    publish();
  };
  const background = () => {
    wasBackgrounded = true;
    interruptRead();
    disconnect();
  };
  const foreground = () => {
    if (document.visibilityState !== "visible") return;
    if (wasBackgrounded && navigator.onLine) {
      wasBackgrounded = false;
      void retry(true);
    } else if (events.readyState === EventSource.CLOSED || failed) {
      void retry();
    }
  };
  const visibility = () => {
    if (document.visibilityState === "hidden") background();
    else foreground();
  };
  const restore = (event: PageTransitionEvent) => {
    if (event.persisted) foreground();
  };
  attach(events);
  if (wasBackgrounded) disconnect();
  window.addEventListener("online", online);
  window.addEventListener("offline", offline);
  window.addEventListener("pagehide", background);
  window.addEventListener("pageshow", restore);
  document.addEventListener("visibilitychange", visibility);
  publish();
  void refresh();

  return {
    refresh: retry,
    close() {
      if (closed) return;
      closed = true;
      pending = undefined;
      cancelRecovery();
      controller.abort();
      disconnect();
      window.removeEventListener("online", online);
      window.removeEventListener("offline", offline);
      window.removeEventListener("pagehide", background);
      window.removeEventListener("pageshow", restore);
      document.removeEventListener("visibilitychange", visibility);
    },
  };
}

export function useWorkspaceSync(
  actor: string | undefined,
  workspace: string,
  read: (workspace: string, signal?: AbortSignal) => Promise<void>,
  revision: { readonly current: number },
) {
  const scope = actor && workspace ? `${actor}:${workspace}` : "";
  const [connection, setConnection] = useState<{
    scope: string;
    state: WorkspaceConnection;
  }>({ scope: "", state: "loading" });
  const current = useRef<ReturnType<typeof connectWorkspace> | null>(null);

  useEffect(() => {
    if (!scope) return;
    const sync = connectWorkspace(
      workspace,
      (signal) => read(workspace, signal),
      (state) => setConnection({ scope, state }),
      revision,
    );
    current.current = sync;
    return () => {
      current.current = null;
      sync.close();
    };
  }, [scope, workspace, read, revision]);

  return {
    connection: connection.scope === scope ? connection.state : "loading",
    refresh: () => current.current?.refresh(),
  };
}
