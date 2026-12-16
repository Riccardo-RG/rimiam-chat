// For background reads only. A tab returning online can receive focus,
// visibilitychange and online together. They should share a single request.
export function observeVisibleReads(
  read: (signal: AbortSignal) => Promise<void>,
  intervalMs: number,
) {
  let current: AbortController | undefined;
  let timeout: ReturnType<typeof setTimeout> | undefined;
  const stop = () => {
    clearTimeout(timeout);
    current?.abort();
    current = undefined;
  };
  const refresh = async () => {
    if (document.hidden || !navigator.onLine) return stop();
    if (current) return;
    const request = new AbortController();
    current = request;
    // A stalled connection must not block all subsequent polling.
    timeout = setTimeout(stop, 30_000);
    try {
      await read(request.signal);
    } finally {
      if (current === request) {
        clearTimeout(timeout);
        current = undefined;
      }
    }
  };
  void refresh();
  const timer = setInterval(refresh, intervalMs);
  window.addEventListener("focus", refresh);
  window.addEventListener("online", refresh);
  window.addEventListener("offline", stop);
  document.addEventListener("visibilitychange", refresh);
  return () => {
    stop();
    clearInterval(timer);
    window.removeEventListener("focus", refresh);
    window.removeEventListener("online", refresh);
    window.removeEventListener("offline", stop);
    document.removeEventListener("visibilitychange", refresh);
  };
}
