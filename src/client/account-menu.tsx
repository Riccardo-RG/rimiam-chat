"use client";
import { useUiLanguage } from "./ui-language";
import { DismissButton } from "./dismiss-button";

import Link from "next/link";
import { useLayoutEffect, useRef } from "react";
import { AppearanceControl } from "./appearance-control";
import { calendarConnectionLabel } from "./calendar-connection-label";
import { initials } from "./conversation-presentation";
import { IdentityImage, IdentityPhotoEditor } from "./identity-photos";
import type { PhotoDirectory } from "../contracts/identity-photos";
import { ProfileLink } from "./participant-profile";
import { WorkspaceIcon } from "./workspace-icon";
import styles from "./account-menu.module.css";
import controls from "./settings-fields.module.css";

export function AccountMenu({
  user,
  returnTo,
  photo,
  photos,
  busy,
  calendarLinked,
  onCalendars,
  onSignOut,
  onGuide,
}: {
  user: { id: string; name: string; emailVerified: boolean };
  returnTo: string;
  photo?: string;
  photos: PhotoDirectory | null;
  busy: boolean;
  calendarLinked: boolean | null | undefined;
  onCalendars: () => void;
  onSignOut: () => void;
  onGuide: () => void;
}) {
  const { t: uiText } = useUiLanguage();
  const menu = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const panel = menu.current;
    const rail = panel?.closest(".workspace-rail");
    const navigation = rail?.querySelector<HTMLElement>(".rail-body");
    if (!panel || !navigation) return;
    // Keep the remaining navigation scrollable above the account panel.
    const observer = new ResizeObserver(() => {
      navigation.style.marginBlockEnd = panel.offsetHeight
        ? `${panel.offsetHeight + 3}px`
        : "";
    });
    observer.observe(panel);
    return () => {
      observer.disconnect();
      navigation.style.marginBlockEnd = "";
    };
  }, []);
  const identity = (
    <>
      <IdentityImage
        className="account-portrait"
        url={photo}
        fallback={initials(user.name)}
      />
      <span className="account-identity-text">
        <strong>{user.name}</strong>
        {user.emailVerified && <small>{uiText("Il mio profilo")}</small>}
      </span>
    </>
  );
  return (
    <div
      ref={menu}
      className={`account-options ${styles.menu} ${controls.fields}`}
    >
      <div className="account-identity">
        {user.emailVerified ? (
          <ProfileLink
            path="/api/v1/profile"
            person={user.id}
            name={user.name}
            photo={photo}
            editable
            onGuide={onGuide}
            photoEditor={
              <IdentityPhotoEditor
                actor={user.id}
                version={photos?.own.version ?? 0}
                present={!!photo}
                available={!!photos}
              />
            }
          >
            {identity}
          </ProfileLink>
        ) : (
          identity
        )}
        <DismissButton
          label={uiText("Chiudi menu account")}
          onClick={(event) => {
            const menu = event.currentTarget.closest("details");
            if (menu) {
              menu.open = false;
              menu.querySelector("summary")?.focus({ preventScroll: true });
            }
          }}
        />
      </div>
      <Link
        className="account-option"
        href={`/account/access?returnTo=${encodeURIComponent(returnTo)}`}
      >
        <WorkspaceIcon name="key" />
        <span>
          {uiText("Metodi di accesso")}
          <small>{uiText("Google e Microsoft")}</small>
        </span>
      </Link>
      {user.emailVerified && (
        <button
          type="button"
          className="account-option"
          onClick={(event) => {
            const menu = event.currentTarget.closest("details");
            if (menu) menu.open = false;
            onCalendars();
          }}
        >
          <WorkspaceIcon name="calendar" />{" "}
          {uiText(calendarConnectionLabel(calendarLinked))}
        </button>
      )}
      {user.emailVerified && (
        <button
          type="button"
          className="account-option"
          onClick={(e) => {
            const menu = e.currentTarget.closest("details");
            if (menu) menu.open = false;
            onGuide();
          }}
        >
          <WorkspaceIcon name="guide" />
          {uiText("Guida a RIMIAM")}
        </button>
      )}
      <details
        className="account-appearance"
        onToggle={({ currentTarget }) => {
          if (!currentTarget.open || !menu.current) return;
          // Keep the summary and all choices in view without moving focus.
          const panel = menu.current;
          const bounds = panel.getBoundingClientRect();
          const section = currentTarget.getBoundingClientRect();
          const roomAbove = section.top - bounds.top - 6;
          const clipped = section.bottom - bounds.bottom + 6;
          if (clipped > 0) panel.scrollTop += Math.min(roomAbove, clipped);
        }}
      >
        <summary className="account-option">
          <WorkspaceIcon name="theme" />
          {uiText(" Aspetto")}
          <span className={styles.swatch} aria-hidden="true" />
          <WorkspaceIcon name="chevron" />
        </summary>
        <div>
          <AppearanceControl showAccent />
        </div>
      </details>
      <div className="account-secondary">
        <Link
          href="/beta"
          target="_blank"
          rel="noopener noreferrer"
          className="account-option"
        >
          <WorkspaceIcon name="guide" />
          {uiText(" Regole della beta")}
        </Link>
        <button
          className="account-option"
          type="button"
          disabled={busy}
          onClick={onSignOut}
        >
          <WorkspaceIcon name="signout" />
          {uiText(" Esci dall’account")}
        </button>
      </div>
    </div>
  );
}
