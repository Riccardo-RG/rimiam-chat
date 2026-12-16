"use client";

import { useEffect } from "react";
import Image from "next/image";
import { registrationConfirmationText } from "@/shared/account-navigation";
import { sessionRetryDelay } from "./auth-client";
import { LoadingStatus } from "./loading-status";
import { useUiLanguage } from "./ui-language";
import styles from "./loading-status.module.css";

export function SessionUnavailable({
  throttled,
  retry,
  registrationConfirmed = false,
}: {
  throttled: boolean;
  retry: () => Promise<void>;
  registrationConfirmed?: boolean;
}) {
  const { t: uiText } = useUiLanguage();
  useEffect(() => {
    if (!throttled) return;
    const timer = window.setTimeout(() => void retry(), sessionRetryDelay());
    return () => window.clearTimeout(timer);
  }, [throttled, retry]);
  if (throttled && !registrationConfirmed)
    return (
      <LoadingStatus fullPage label={uiText("Verifica della sessione…")} />
    );
  return (
    <main className={`${styles.page} ${styles.recovery}`}>
      <Image
        src="/brand/rimiam-mark.svg"
        width={48}
        height={48}
        alt="RIMIAM"
        unoptimized
      />
      {registrationConfirmed && (
        <p role="status">{uiText(registrationConfirmationText())}</p>
      )}
      {!throttled && (
        <>
          <p role="alert">{uiText("Verifica della sessione non riuscita.")}</p>
          <button type="button" onClick={() => void retry()}>
            {uiText("Riprova")}
          </button>
        </>
      )}
    </main>
  );
}
