import { afterEach, describe, expect, it, vi } from "vitest";
import { observeVisibleReads } from "../src/client/visible-reads";

function browser() {
  vi.useFakeTimers();
  const tab = Object.assign(new EventTarget(), { hidden: false });
  const network = { onLine: true };
  vi.stubGlobal("document", tab);
  vi.stubGlobal("window", new EventTarget());
  vi.stubGlobal("navigator", network);
  return { tab, network };
}

afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

describe("visible polling", () => {
  it("shares a foreground request across overlapping browser events", async () => {
    browser();
    const read = vi.fn(async () => {});
    const close = observeVisibleReads(read, 4000);
    window.dispatchEvent(new Event("online"));
    document.dispatchEvent(new Event("visibilitychange"));
    window.dispatchEvent(new Event("focus"));
    expect(read).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(4000);
    expect(read).toHaveBeenCalledTimes(2);
    close();
    expect(vi.getTimerCount()).toBe(0);
    window.dispatchEvent(new Event("focus"));
    expect(read).toHaveBeenCalledTimes(2);
  });

  it("cancels stale reads and resumes only when online and visible", async () => {
    const { network, tab } = browser();
    const requests: { signal: AbortSignal; finish: () => void }[] = [];
    const close = observeVisibleReads(
      (signal) =>
        new Promise<void>((finish) => requests.push({ signal, finish })),
      4000,
    );
    tab.hidden = true;
    document.dispatchEvent(new Event("visibilitychange"));
    expect(requests[0].signal.aborted).toBe(true);
    await vi.advanceTimersByTimeAsync(8000);
    expect(requests).toHaveLength(1);
    tab.hidden = false;
    document.dispatchEvent(new Event("visibilitychange"));
    expect(requests).toHaveLength(2);
    network.onLine = false;
    window.dispatchEvent(new Event("offline"));
    expect(requests[1].signal.aborted).toBe(true);
    window.dispatchEvent(new Event("focus"));
    await vi.advanceTimersByTimeAsync(4000);
    expect(requests).toHaveLength(2);
    network.onLine = true;
    window.dispatchEvent(new Event("online"));
    requests[1].finish();
    await vi.advanceTimersByTimeAsync(4000);
    expect(requests).toHaveLength(3);
    close();
    expect(requests[2].signal.aborted).toBe(true);
    expect(vi.getTimerCount()).toBe(0);
  });

  it("recovers if a visible request never resolves", async () => {
    browser();
    const signals: AbortSignal[] = [];
    const close = observeVisibleReads(
      (signal) => new Promise<void>(() => signals.push(signal)),
      4000,
    );
    await vi.advanceTimersByTimeAsync(32_000);
    expect(signals).toHaveLength(2);
    expect(signals[0].aborted).toBe(true);
    expect(signals[1].aborted).toBe(false);
    close();
  });
});
