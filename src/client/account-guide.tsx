"use client";

import { useEffect, useRef, useState } from "react";
import { accountGuideSchema } from "../contracts/account-guide";
import { api } from "./api";
import { useUiLanguage } from "./ui-language";
import { WorkspaceIcon } from "./workspace-icon";
import { DismissButton } from "./dismiss-button";
import styles from "./account-guide.module.css";

const path = "/api/v1/account-guide";
export async function dismissGuide(actor: string) {
  const state = accountGuideSchema.parse(
    await api(path, { expectedActorId: actor }),
  );
  if (state.actorId !== actor || !state.dismissed)
    throw new Error("AUTH_CONTEXT_CHANGED");
  window.dispatchEvent(new Event("rimiam:guide-changed"));
}
export function GuideInvitation({
  actor,
  start,
}: {
  actor: string;
  start: () => void;
}) {
  const { t } = useUiLanguage();
  const [visible, setVisible] = useState(false),
    [busy, setBusy] = useState(false),
    [failed, setFailed] = useState(false);
  useEffect(() => {
    const controller = new AbortController();
    let read = 0;
    function refresh() {
      const current = ++read;
      void api(path, undefined, controller.signal)
        .then((result) => {
          const state = accountGuideSchema.parse(result);
          if (!controller.signal.aborted && current === read)
            setVisible(state.actorId === actor && !state.dismissed);
        })
        .catch(() => {});
    }
    function visibleAgain() {
      if (!document.hidden) refresh();
    }
    refresh();
    document.addEventListener("visibilitychange", visibleAgain);
    window.addEventListener("focus", refresh);
    window.addEventListener("rimiam:guide-changed", refresh);
    return () => {
      controller.abort();
      document.removeEventListener("visibilitychange", visibleAgain);
      window.removeEventListener("focus", refresh);
      window.removeEventListener("rimiam:guide-changed", refresh);
    };
  }, [actor]);
  async function acknowledge(open: boolean) {
    if (busy) return;
    setBusy(true);
    setFailed(false);
    try {
      await dismissGuide(actor);
      setVisible(false);
      if (open) start();
    } catch {
      setFailed(true);
    } finally {
      setBusy(false);
    }
  }
  if (!visible) return null;
  return (
    <aside className={styles.invitation} aria-label={t("Guida a RIMIAM")}>
      <WorkspaceIcon name="guide" />
      <strong>{t("Vuoi fare un giro in RIMIAM?")}</strong>
      <div>
        <button
          type="button"
          className="quiet"
          disabled={busy}
          onClick={() => void acknowledge(false)}
        >
          {t("Salta")}
        </button>
        <button
          type="button"
          disabled={busy}
          onClick={() => void acknowledge(true)}
        >
          {t("Fammi vedere")}
        </button>
      </div>
      {failed && (
        <small role="alert">
          {t("Non riesco a salvare la scelta. Riprova.")}
        </small>
      )}
    </aside>
  );
}

type Room = { id: string; name: string };
const groupStops = [
  "home",
  "chat",
  "commands",
  "direction",
  "shared",
  "settings",
] as const;
const personalStops = [
  "home",
  "personalChat",
  "documents",
  "settings",
] as const;
export type GuideStop =
  (typeof groupStops)[number] | (typeof personalStops)[number];
export type GuideTour = {
  stops: readonly GuideStop[];
  index: number;
  room?: Room;
};
export function startGuideTour(room?: Room, insideGroup = false): GuideTour {
  return {
    stops: room
      ? insideGroup
        ? groupStops.slice(1)
        : groupStops
      : personalStops,
    index: 0,
    room,
  };
}

export function AccountGuide({
  tour,
  rooms,
  select,
  move,
  close,
  busy,
}: {
  tour: GuideTour;
  rooms: Room[];
  select: (room: Room) => void;
  move: (offset: number) => void;
  close: () => void;
  busy: boolean;
}) {
  const { t } = useUiLanguage();
  const heading = useRef<HTMLHeadingElement>(null);
  const stop = tour.stops[tour.index];
  useEffect(() => {
    heading.current?.focus({ preventScroll: true });
  }, [stop]);
  const content: Record<GuideStop, [string, string]> = {
    home: [
      "Parti dai tuoi spazi",
      tour.room
        ? "Scegli lo spazio da esplorare. La guida si aprirà nella sua chat."
        : "Dalla Home puoi aprire la tua chat privata, i documenti e le impostazioni di Emme.",
    ],
    chat: [
      "La chat del tuo spazio",
      "Apri il menu accanto a «Invia» e scegli «Coinvolgi Emme». Quando invii, domanda e risposta restano nella chat.",
    ],
    commands: [
      "I comandi della chat",
      "Qui trovi i comandi disponibili. Puoi richiamarli anche scrivendo / nella chat.",
    ],
    direction: [
      "Gli strumenti dello spazio",
      "In Direzione trovi l’obiettivo e le decisioni del gruppo. Puoi riaprirla dal menu Strumenti.",
    ],
    shared: [
      "Ritrova quello che avete condiviso",
      "In Condivisi trovi file, foto e link dello spazio. Apri una foto in Media e scegli «Vai al messaggio» per tornare alla conversazione.",
    ],
    personalChat: [
      "La tua chat privata",
      "Qui parli in privato con Emme. Ritrovi le tue conversazioni quando torni.",
    ],
    documents: [
      "Documenti personali",
      "Qui ritrovi i tuoi file, le foto e le note. Decidi tu cosa condividere con uno spazio.",
    ],
    settings: [
      "Modello e istruzioni",
      tour.room
        ? "Il modello riceve le regole di RIMIAM e le istruzioni dello spazio. Chi ha creato lo spazio può scegliere il modello e indicare come deve rispondere."
        : "Per «Tu ed Emme» scegli il modello e le istruzioni su come rispondere. Puoi leggere le regole di RIMIAM che il modello riceve.",
    ],
  };
  const [title, copy] = content[stop];
  const last = tour.index === tour.stops.length - 1;
  return (
    <section className={styles.step} aria-label={t("Guida a RIMIAM")}>
      <div className={styles.progress}>
        <WorkspaceIcon name="guide" />
        <span>
          {t("Passaggio {0} di {1}", tour.index + 1, tour.stops.length)}
        </span>
        <DismissButton onClick={close} />
      </div>
      <h2 tabIndex={-1} ref={heading}>
        {t(title)}
      </h2>
      <p>{t(copy)}</p>
      {stop === "home" && tour.room && rooms.length > 1 && (
        <label>
          {t("Spazio da esplorare")}
          <select
            value={tour.room.id}
            onChange={(e) => {
              const room = rooms.find((item) => item.id === e.target.value);
              if (room) select(room);
            }}
          >
            {rooms.map((room) => (
              <option key={room.id} value={room.id}>
                {room.name}
              </option>
            ))}
          </select>
        </label>
      )}
      <div className={styles.controls}>
        {tour.index > 0 && (
          <button
            type="button"
            className="quiet"
            disabled={busy}
            onClick={() => move(-1)}
          >
            {t("Indietro")}
          </button>
        )}
        <button
          type="button"
          disabled={busy}
          onClick={last ? close : () => move(1)}
        >
          {last ? t("Fine") : t("Avanti")}
        </button>
      </div>
    </section>
  );
}
