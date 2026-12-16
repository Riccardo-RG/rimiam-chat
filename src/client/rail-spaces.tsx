"use client";

import { useState, useSyncExternalStore } from "react";
import type { PhotoDirectory } from "@/contracts/identity-photos";
import { useUiLanguage } from "./ui-language";
import { IdentityImage, photoUrl } from "./identity-photos";
import { WorkspaceIcon } from "./workspace-icon";
import styles from "./navigation-rail.module.css";

const changed = "rimiam-pins-changed";

function subscribe(notify: () => void) {
  window.addEventListener("storage", notify);
  window.addEventListener(changed, notify);
  return () => {
    window.removeEventListener("storage", notify);
    window.removeEventListener(changed, notify);
  };
}
function read(key: string) {
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
}
function pinnedIds(value: string | null): Set<string> {
  try {
    const ids: unknown = value && JSON.parse(value);
    if (Array.isArray(ids))
      return new Set(ids.filter((id) => typeof id === "string"));
  } catch {
    // A corrupted preference must never block access to the actual directory.
  }
  return new Set();
}

export function RailSpaces({
  actor,
  spaces,
  photos,
  current,
  choose,
}: {
  actor: string;
  spaces: readonly { id: string; name: string }[];
  photos?: PhotoDirectory["rooms"];
  current: string;
  choose: (id: string) => void;
}) {
  const { t } = useUiLanguage();
  const key = "rimiam:rail-pins:" + actor;
  const saved = useSyncExternalStore(
    subscribe,
    () => read(key),
    () => null,
  );
  const [unavailable, setUnavailable] = useState(false);
  const pins = pinnedIds(saved);
  // Only render spaces from the current authorised directory. Keep both
  // sections in activity order and leave the Home directory untouched.
  const fixed = spaces.filter((space) => pins.has(space.id));
  const recent = spaces.filter((space) => !pins.has(space.id));
  function toggle(id: string) {
    const next = pinnedIds(read(key));
    if (!next.delete(id)) next.add(id);
    try {
      if (next.size) localStorage.setItem(key, JSON.stringify([...next]));
      else localStorage.removeItem(key);
      setUnavailable(false);
      window.dispatchEvent(new Event(changed));
    } catch {
      setUnavailable(true);
    }
  }
  return (
    <nav className={styles.spacesList} aria-label={t("I tuoi spazi")}>
      {[...fixed, ...recent].map((space, index) => {
        const photo = photoUrl(photos?.[space.id], space.id);
        const pinned = pins.has(space.id);
        const label = pinned ? t("Rimuovi dai fissati") : t("Fissa spazio");
        return (
          <div
            className={styles.spaceRow}
            key={space.id}
            data-pinned={pinned || undefined}
            data-last-pin={
              (index === fixed.length - 1 && recent.length > 0) || undefined
            }
          >
            <button
              type="button"
              className="rail-link"
              title={space.name}
              aria-current={space.id === current ? "location" : undefined}
              onClick={() => choose(space.id)}
            >
              {photo ? (
                <IdentityImage
                  className="rail-space-photo"
                  url={photo}
                  fallback={<WorkspaceIcon name="space" />}
                />
              ) : (
                <WorkspaceIcon name="space" />
              )}
              <span className="rail-space-name" id={"rail-space-" + space.id}>
                {space.name}
              </span>
            </button>
            <button
              type="button"
              className={styles.pin}
              title={label}
              aria-label={label}
              aria-describedby={"rail-space-" + space.id}
              onClick={() => toggle(space.id)}
            >
              <WorkspaceIcon name="pin" size={16} />
            </button>
          </div>
        );
      })}
      {unavailable && (
        <small role="status">
          {t("Impossibile salvare la preferenza su questo dispositivo.")}
        </small>
      )}
    </nav>
  );
}
