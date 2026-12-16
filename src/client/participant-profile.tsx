"use client";
import { useUiLanguage } from "./ui-language";
import { DismissButton } from "./dismiss-button";

import {
  useEffect,
  useId,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { createPortal } from "react-dom";
import {
  changeOwnProfileSchema,
  participantProfileSchema,
  type ParticipantProfile,
} from "../contracts/participant-profile";
import { api, errorText } from "./api";
import { IdentityImage } from "./identity-photos";
import { initials } from "./conversation-presentation";
import { WorkspaceIcon } from "./workspace-icon";
import styles from "./participant-profile.module.css";
import controls from "./settings-fields.module.css";
import {
  phoneCountries,
  phoneEditCharacters,
  phoneToSave,
  readPhone,
  type PhoneDraft,
} from "./profile-phone";

type ProfileProps = {
  path: string;
  person: string;
  name: string;
  photo?: string;
  editable?: boolean;
  onGuide?: () => void;
  photoEditor?: ReactNode;
};

export function ProfileLink(
  props: ProfileProps & { children: ReactNode; label?: string },
) {
  const { t: uiText } = useUiLanguage();
  const [open, setOpen] = useState(false);
  const opener = useRef<HTMLButtonElement>(null);
  return (
    <>
      <button
        ref={opener}
        type="button"
        className={styles.trigger}
        aria-haspopup="dialog"
        aria-label={
          props.label ??
          (props.editable
            ? undefined
            : uiText("Apri il profilo di {0}", String(props.name)))
        }
        onClick={(event) => {
          event.currentTarget.focus({ preventScroll: true });
          setOpen(true);
        }}
      >
        {props.children}
      </button>
      {open &&
        createPortal(
          <ProfileCard
            key={props.path + props.person}
            {...props}
            dismiss={() => {
              setOpen(false);
              const closedMenu = opener.current?.closest("details:not([open])");
              // Native dialog restores focus. Supply a visible fallback only when
              // its opener was hidden by outside dismissal of the account menu.
              if (closedMenu && document.activeElement === document.body)
                closedMenu
                  .querySelector("summary")
                  ?.focus({ preventScroll: true });
            }}
          />,
          document.body,
        )}
    </>
  );
}

function ProfileCard({
  path,
  person,
  name,
  photo,
  editable,
  photoEditor,
  onGuide,
  dismiss,
}: ProfileProps & { dismiss: () => void }) {
  const { t: uiText, locale } = useUiLanguage();
  const dialog = useRef<HTMLDialogElement>(null),
    heading = useId();
  const [profile, setProfile] = useState<ParticipantProfile | null>(null);
  const [error, setError] = useState(""),
    [notice, setNotice] = useState("");
  const [draft, setDraft] = useState<PhoneDraft | null>(null),
    [busy, setBusy] = useState(false);
  const draftVersion = useRef<number | null>(null);
  const [refresh, setRefresh] = useState(0);
  const saving = useRef(false);
  const [rejected, setRejected] = useState(false);
  const phoneErrorId = useId(),
    phoneHelpId = useId();
  const phone = draft ?? readPhone(profile?.phone ?? "");
  const submittedPhone = phoneToSave(phone);
  const phoneError = rejected
    ? uiText("Usa solo cifre e separatori telefonici.")
    : draft && submittedPhone === undefined
      ? uiText(
          "Inserisci un numero con 6–15 cifre, oppure lascia il campo vuoto.",
        )
      : "";
  const sortedCountries = useMemo(
    () =>
      [...phoneCountries].sort((a, b) =>
        a[locale].localeCompare(b[locale], locale),
      ),
    [locale],
  );
  function editPhone(next: PhoneDraft) {
    if (!profile) return;
    draftVersion.current ??= profile.version;
    setDraft(next);
    setRejected(false);
    setNotice("");
  }
  useEffect(() => {
    if (!dialog.current?.open) dialog.current?.showModal();
  }, []);
  useEffect(() => {
    let request: AbortController | undefined;
    async function read() {
      request?.abort();
      const controller = new AbortController();
      request = controller;
      try {
        const value = participantProfileSchema.parse(
          await api(path, undefined, controller.signal),
        );
        if (value.id !== person) throw new Error("PROFILE_NOT_AVAILABLE");
        if (!controller.signal.aborted) {
          setProfile(value);
          setError("");
        }
      } catch (e) {
        if (!controller.signal.aborted) {
          setProfile(null);
          setError(
            e instanceof Error && e.message === "NETWORK_UNAVAILABLE"
              ? errorText(e)
              : uiText("Il profilo non è disponibile in questa conversazione."),
          );
        }
      }
    }
    void read();
    const restore = () => {
      if (!document.hidden && !saving.current) void read();
    };
    document.addEventListener("visibilitychange", restore);
    return () => {
      request?.abort();
      document.removeEventListener("visibilitychange", restore);
    };
  }, [path, person, refresh, uiText]);

  async function save() {
    if (
      !profile ||
      !editable ||
      saving.current ||
      !draft ||
      phoneError ||
      submittedPhone === undefined
    )
      return;
    const parsed = changeOwnProfileSchema.safeParse({
      expectedActorId: person,
      expectedVersion: draftVersion.current ?? profile.version,
      phone: submittedPhone,
    });
    if (!parsed.success) {
      setNotice(
        uiText(
          "Inserisci un numero con 6–15 cifre, oppure lascia il campo vuoto.",
        ),
      );
      return;
    }
    saving.current = true;
    setBusy(true);
    setNotice("");
    try {
      const updated = participantProfileSchema.parse(
        await api(path, parsed.data),
      );
      if (updated.id !== person) throw new Error("AUTH_CONTEXT_CHANGED");
      setProfile(updated);
      setDraft(null);
      draftVersion.current = null;
      setNotice(
        updated.phone ? uiText("Numero salvato.") : uiText("Numero rimosso."),
      );
    } catch (e) {
      if (e instanceof Error && e.message === "PROFILE_VERSION_CHANGED") {
        setDraft(null);
        draftVersion.current = null;
        setNotice(
          uiText(
            "Il profilo è cambiato. Controlla il numero aggiornato prima di modificarlo.",
          ),
        );
      } else setNotice(errorText(e));
      setRefresh((v) => v + 1);
    } finally {
      saving.current = false;
      setBusy(false);
    }
  }
  return (
    <dialog
      ref={dialog}
      className={`${styles.card} ${controls.fields}`}
      aria-labelledby={heading}
      onClose={(event) => {
        if (event.target === event.currentTarget) dismiss();
      }}
      onKeyDown={(e) => {
        if (e.key === "Escape") e.stopPropagation();
      }}
      onClick={(e) => {
        if (e.target !== e.currentTarget) return;
        const r = e.currentTarget.getBoundingClientRect();
        if (
          e.clientX < r.left ||
          e.clientX > r.right ||
          e.clientY < r.top ||
          e.clientY > r.bottom
        )
          dialog.current?.close();
      }}
    >
      <header>
        <span>{uiText("Profilo")}</span>
        <DismissButton onClick={() => dialog.current?.close()} />
      </header>
      <div className={styles.identity}>
        <IdentityImage
          className={styles.portrait}
          url={profile ? photo : undefined}
          fallback={initials(name)}
          profileName={name}
        />
        <div>
          <h2 id={heading}>{profile?.name ?? name}</h2>
          {profile && (
            <a href={"mailto:" + profile.email} title={uiText("Email")}>
              {profile.email}
            </a>
          )}
        </div>
      </div>
      {profile ? (
        <>
          {editable && photoEditor}
          {!editable && profile.phone && (
            <a
              className={styles.call}
              href={"tel:" + profile.phone.replace(/[^\d+]/g, "")}
              title={uiText("Telefono")}
            >
              <WorkspaceIcon name="phone" />
              {profile.phone}
            </a>
          )}
          {editable && (
            <form
              onSubmit={(e) => {
                e.preventDefault();
                void save();
              }}
            >
              <label>
                {uiText("Paese e prefisso")}
                <select
                  value={phone.country}
                  disabled={busy}
                  onChange={(e) => {
                    const country = e.target.value;
                    let number = phone.number;
                    if (!country) number = submittedPhone ?? number;
                    else if (!phone.country && number.startsWith("+")) {
                      const dial = phoneCountries.find(
                        (c) => c.iso === country,
                      )?.dial;
                      if (dial && number.startsWith("+" + dial))
                        number = number.slice(1 + dial.length);
                      else if (number) {
                        // Preserve the subscriber digits when correcting an international prefix.
                        const old = phoneCountries.find((c) =>
                          number.startsWith("+" + c.dial),
                        );
                        if (old) number = number.slice(1 + old.dial.length);
                      }
                    }
                    editPhone({ country, number });
                  }}
                >
                  {sortedCountries.map((c) => (
                    <option key={c.iso} value={c.iso}>
                      {c[locale]} (+{c.dial})
                    </option>
                  ))}
                  <option value="">
                    {uiText("Altro prefisso internazionale")}
                  </option>
                </select>
              </label>
              <label>
                {uiText("Telefono (facoltativo)")}
                <input
                  type="tel"
                  autoComplete={phone.country ? "tel-national" : "tel"}
                  placeholder={phone.country ? undefined : "+…"}
                  disabled={busy}
                  aria-invalid={Boolean(phoneError)}
                  aria-describedby={
                    phoneError ? phoneHelpId + " " + phoneErrorId : phoneHelpId
                  }
                  value={phone.number}
                  onChange={(e) => {
                    const value = e.target.value;
                    if (value.length > 32 || !phoneEditCharacters.test(value)) {
                      setRejected(true);
                      return;
                    }
                    const inputType = (e.nativeEvent as InputEvent).inputType;
                    const enteringPrefix =
                      value.startsWith("00") &&
                      (phone.number === "0" ||
                        phone.number === "" ||
                        inputType === "insertFromPaste" ||
                        inputType === "insertReplacementText" ||
                        !phone.country);
                    const entered = enteringPrefix
                      ? "+" + value.slice(2)
                      : value;
                    editPhone(
                      entered.startsWith("+")
                        ? readPhone(entered, phone.country)
                        : { ...phone, number: value },
                    );
                  }}
                />
              </label>
              {phoneError && (
                <small id={phoneErrorId} role="status">
                  {phoneError}
                </small>
              )}
              <small id={phoneHelpId}>
                {uiText(
                  "Chi condivide uno spazio o una chat privata con te può vedere la tua email e il numero che scegli di aggiungere.",
                )}
              </small>
              <button
                type="submit"
                data-action="primary"
                disabled={
                  busy ||
                  draft === null ||
                  Boolean(phoneError) ||
                  submittedPhone === profile.phone
                }
              >
                {busy ? uiText("Salvataggio…") : uiText("Salva numero")}
              </button>
              {notice && <p role="status">{notice}</p>}
            </form>
          )}
          {editable && onGuide && (
            <button
              type="button"
              className={`quiet ${styles.guide}`}
              onClick={() => {
                dialog.current?.close();
                onGuide();
              }}
            >
              <WorkspaceIcon name="guide" />
              {uiText("Guida a RIMIAM")}
              <WorkspaceIcon name="chevron" />
            </button>
          )}
        </>
      ) : error ? (
        <>
          <p role="alert">{error}</p>
          <button
            type="button"
            className="quiet"
            onClick={() => setRefresh((v) => v + 1)}
          >
            {uiText("Riprova")}
          </button>
        </>
      ) : (
        <p role="status">{uiText("Caricamento del profilo…")}</p>
      )}
    </dialog>
  );
}
