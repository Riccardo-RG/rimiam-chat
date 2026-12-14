"use client";

import type { ConversationDirectoryEntry } from "@/contracts/conversation-reading";
import type { DirectEntry } from "@/contracts/direct-chat";
import type { PhotoDirectory } from "@/contracts/identity-photos";
import {
  chatClock,
  initials,
  mobileDayLabel,
} from "@/shared/conversation-presentation";
import { IdentityImage, photoUrl } from "./identity-photos";
import { useUiLanguage } from "./ui-language";
import { WorkspaceIcon } from "./workspace-icon";
import styles from "./conversation-directory.module.css";

type SpaceEntry = Pick<ConversationDirectoryEntry, "id" | "name"> &
  Partial<ConversationDirectoryEntry>;
type Entry =
  ({ kind: "space" } & SpaceEntry) | ({ kind: "direct" } & DirectEntry);
export type DirectoryFilter = "all" | "unread" | "mentions";

export function ConversationDirectory({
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
  const today = new Date(),
    yesterday = new Date(today);
  yesterday.setDate(yesterday.getDate() - 1);
  const groups = new Map<string, Entry[]>();
  for (const room of rooms) {
    if (filter === "unread" && !room.unreadCount) continue;
    if (
      filter === "mentions" &&
      (room.kind !== "space" || !room.firstMentionId)
    )
      continue;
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
                onClick={() => setFilter(id)}
              >
                {label}
              </button>
            ))}
          </div>
          <span className={styles.today}>
            {today.toLocaleDateString(locale, {
              weekday: "long",
              day: "numeric",
              month: "long",
            })}
          </span>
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
              const unread = room.unreadCount ?? 0;
              const photo =
                direct && room.photoVersion
                  ? `/api/v1/direct-chats/${room.id}/photo?v=${room.photoVersion}`
                  : undefined;
              const openLabel = [
                room.name,
                direct ? t("Chat privata") : t("Spazio"),
                unread ? t("{0} messaggi non letti", unread) : "",
                preview,
              ]
                .filter(Boolean)
                .join(" · ");
              return (
                <li
                  key={room.id}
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
                  {(preview || custom) && (
                    <div className={styles.snippet}>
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
          {!rooms.length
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
