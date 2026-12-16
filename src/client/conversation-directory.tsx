"use client";

import { useId, useRef, useState } from "react";
import type { ConversationDirectoryEntry } from "@/contracts/conversation-reading";
import type { DirectEntry } from "@/contracts/direct-chat";
import type { PhotoDirectory } from "@/contracts/identity-photos";
import {
  chatClock,
  foldChatSearch,
  initials,
  mobileDayLabel,
} from "@/shared/conversation-presentation";
import { IdentityImage, photoUrl } from "./identity-photos";
import { useUiLanguage } from "./ui-language";
import { WorkspaceIcon } from "./workspace-icon";
import { useConversationDrafts } from "./conversation-drafts";
import styles from "./conversation-directory.module.css";

type SpaceEntry = Pick<ConversationDirectoryEntry, "id" | "name"> &
  Partial<ConversationDirectoryEntry>;
type Entry =
  ({ kind: "space" } & SpaceEntry) | ({ kind: "direct" } & DirectEntry);
export type DirectoryFilter = "all" | "unread" | "mentions";

export function ConversationDirectory({
  actor,
  session,
  rooms,
  photos,
  assistantLabels,
  filter,
  setFilter,
  openSpace,
  openDirect,
  openMessage,
  pendingInvite,
  error,
}: {
  actor: string;
  session: string;
  rooms: Entry[];
  photos: PhotoDirectory["rooms"] | undefined;
  assistantLabels: ReadonlyMap<string, string>;
  filter: DirectoryFilter;
  setFilter: (filter: DirectoryFilter) => void;
  openSpace: (id: string) => void;
  openDirect: (id: string) => void;
  openMessage: (room: string, message: string) => void;
  pendingInvite: boolean;
  error: string;
}) {
  const { t, locale } = useUiLanguage();
  const drafts = useConversationDrafts(rooms, actor, session);
  const [query, setQuery] = useState<string | null>(null);
  const toggle = useRef<HTMLButtonElement>(null);
  const filterId = useId();
  const term = foldChatSearch(query?.trim() ?? "");
  function closeSearch() {
    setQuery(null);
    toggle.current?.focus({ preventScroll: true });
  }
  const today = new Date(),
    yesterday = new Date(today);
  yesterday.setDate(yesterday.getDate() - 1);
  const groups = new Map<string, Entry[]>();
  const counts = { unread: 0, mentions: 0 };
  for (const room of rooms) {
    if (term && !foldChatSearch(room.name).includes(term)) continue;
    const mentioned = room.kind === "space" && room.firstMentionId;
    if (room.unreadCount) counts.unread++;
    if (mentioned) counts.mentions++;
    if (filter === "unread" && !room.unreadCount) continue;
    if (filter === "mentions" && !mentioned) continue;
    const stamp = room.lastActivityAt;
    let day = t("In precedenza");
    if (stamp && Number.isFinite(Date.parse(stamp))) {
      const localDate = new Date(stamp).toDateString();
      if (localDate === today.toDateString()) day = t("Oggi");
      else if (localDate === yesterday.toDateString()) day = t("Ieri");
      else day = mobileDayLabel(stamp, today, locale);
    }
    const group = groups.get(day);
    if (group) group.push(room);
    else groups.set(day, [room]);
  }
  return (
    <section
      className={styles.directory}
      aria-label={t("Elenco degli spazi disponibili")}
    >
      <h2 className="sr-only">{t("Conversazioni")}</h2>
      {rooms.length > 0 && (
        <div className={styles.toolbar}>
          <div
            className={styles.filters}
            role="group"
            aria-label={t("Filtra le conversazioni")}
          >
            {(
              [
                ["all", t("Tutte")],
                ["unread", t("Da leggere")],
                ["mentions", t("Menzioni")],
              ] as const
            ).map(([id, label]) => (
              <button
                type="button"
                key={id}
                aria-pressed={filter === id}
                aria-describedby={id === "all" ? undefined : filterId + id}
                onClick={() => setFilter(id)}
              >
                {label}
                {id !== "all" && (
                  <span hidden id={filterId + id}>
                    {t("Conversazioni")} · {counts[id]}
                  </span>
                )}
                {id !== "all" && counts[id] > 0 && (
                  <span className={styles.filterCount} aria-hidden="true">
                    {counts[id] > 99 ? "99+" : counts[id]}
                  </span>
                )}
              </button>
            ))}
          </div>
          {query === null ? (
            <span className={styles.today}>
              {today.toLocaleDateString(locale, {
                weekday: "long",
                day: "numeric",
                month: "long",
              })}
            </span>
          ) : (
            <input
              className={styles.search}
              type="search"
              autoFocus
              autoComplete="off"
              aria-label={t("Cerca persone e spazi")}
              placeholder={t("Cerca persone e spazi")}
              value={query}
              onChange={(event) => setQuery(event.target.value)}
              onKeyDown={(event) => {
                if (event.key === "Escape" && !event.nativeEvent.isComposing) {
                  event.preventDefault();
                  event.stopPropagation();
                  closeSearch();
                }
              }}
            />
          )}
          <button
            ref={toggle}
            className={styles.toggle}
            type="button"
            aria-expanded={query !== null}
            aria-label={
              query === null
                ? t("Cerca persone e spazi")
                : t("Chiudi la ricerca")
            }
            title={
              query === null
                ? t("Cerca persone e spazi")
                : t("Chiudi la ricerca")
            }
            onClick={() => (query === null ? setQuery("") : closeSearch())}
          >
            <WorkspaceIcon name={query === null ? "search" : "close"} />
          </button>
        </div>
      )}
      {error && (
        <p role="status">
          {t("Chat private non disponibili. ")}
          {error}
        </p>
      )}
      {Array.from(groups, ([day, items]) => (
        <div key={day} className={styles.day}>
          <h3>{day}</h3>
          <ul aria-label={day}>
            {items.map((room) => {
              const direct = room.kind === "direct";
              const preview = room.previewDeleted
                ? t("Messaggio eliminato")
                : room.preview;
              const custom = direct ? undefined : assistantLabels.get(room.id);
              const draft = drafts.has(room.kind + ":" + room.id);
              const unread = room.unreadCount ?? 0;
              const photo =
                direct && room.photoVersion
                  ? `/api/v1/direct-chats/${room.id}/photo?v=${room.photoVersion}`
                  : undefined;
              const openLabel = [
                room.name,
                direct ? t("Chat privata") : t("Spazio"),
                unread ? t("{0} messaggi non letti", unread) : "",
                draft ? t("Bozza") : "",
                preview,
              ]
                .filter(Boolean)
                .join(" · ");
              return (
                <li
                  key={room.kind + ":" + room.id}
                  className={styles.row}
                  data-unread={unread > 0 || undefined}
                  data-mentioned={
                    (!direct && !!room.firstMentionId) || undefined
                  }
                >
                  {photo && (
                    <IdentityImage
                      className={`${styles.face} ${styles.contactPhoto}`}
                      url={photo}
                      profileName={room.name}
                      fallback={initials(room.name)}
                    />
                  )}
                  <div className={styles.lead}>
                    <button
                      type="button"
                      className={styles.open}
                      aria-label={openLabel}
                      onClick={() =>
                        direct ? openDirect(room.id) : openSpace(room.id)
                      }
                    >
                      {!photo &&
                        (direct ? (
                          <IdentityImage
                            className={`${styles.face} ${styles.person}`}
                            fallback={initials(room.name)}
                          />
                        ) : (
                          <IdentityImage
                            className={`${styles.face} ${styles.groupFace} directory-thumb`}
                            url={photoUrl(photos?.[room.id], room.id)}
                            fallback={
                              <WorkspaceIcon
                                name="space"
                                className={styles.spiral}
                              />
                            }
                          />
                        ))}
                      <strong title={room.name}>{room.name}</strong>
                      {unread > 0 && (
                        <span className={styles.unread} aria-hidden="true">
                          {unread}
                        </span>
                      )}
                    </button>
                    {!direct && room.firstMentionId && (
                      <button
                        type="button"
                        className={styles.mention}
                        aria-label={t(
                          "Apri la prima menzione in {0}",
                          room.name,
                        )}
                        onClick={() =>
                          room.firstMentionId &&
                          openMessage(room.id, room.firstMentionId)
                        }
                      >
                        <span>@ {room.mentionCount}</span>
                      </button>
                    )}
                    {direct && (
                      <small className={styles.privacy}>
                        <span>{t("Chat privata")}</span>
                        <span>{t("Privata")}</span>
                      </small>
                    )}
                  </div>
                  {room.lastActivityAt &&
                    Number.isFinite(Date.parse(room.lastActivityAt)) && (
                      <time
                        dateTime={room.lastActivityAt}
                        className={styles.time}
                      >
                        {chatClock(room.lastActivityAt, locale)}
                      </time>
                    )}
                  {(draft || preview || custom) && (
                    <div className={styles.snippet}>
                      {draft && (
                        <span className={styles.draft}>{t("Bozza")}</span>
                      )}
                      {preview && <span>{preview}</span>}
                      {custom && <small>{custom}</small>}
                    </div>
                  )}
                  {!direct && room.firstRequestId && (
                    <button
                      type="button"
                      className={styles.request}
                      onClick={() =>
                        room.firstRequestId &&
                        openMessage(room.id, room.firstRequestId)
                      }
                    >
                      {t("Da decidere · ")}
                      {room.requestCount}
                    </button>
                  )}
                </li>
              );
            })}
          </ul>
        </div>
      ))}
      {groups.size === 0 && (rooms.length > 0 || !pendingInvite) ? (
        <p className={styles.empty} role="status">
          <WorkspaceIcon
            name={term ? "search" : !rooms.length ? "space" : "check"}
          />
          {term
            ? t("Nessuna conversazione trovata.")
            : !rooms.length
              ? t(
                  "Non hai ancora spazi. Per entrare in quello di un’altra persona, apri il suo invito.",
                )
              : filter === "mentions"
                ? t("Nessuna menzione da leggere.")
                : t("Nessun messaggio da leggere.")}
        </p>
      ) : null}
    </section>
  );
}
