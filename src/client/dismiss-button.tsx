"use client";

import type { MouseEventHandler } from "react";
import { useUiLanguage } from "./ui-language";
import { WorkspaceIcon } from "./workspace-icon";
import styles from "./dismiss-button.module.css";

export function DismissButton({
  onClick,
  label,
}: {
  onClick: MouseEventHandler<HTMLButtonElement>;
  label?: string;
}) {
  const { t } = useUiLanguage();
  const name = label ?? t("Chiudi");
  return (
    <button
      type="button"
      className={`icon-button ${styles.dismiss}`}
      aria-label={name}
      title={name}
      onClick={onClick}
    >
      <WorkspaceIcon name="close" className={styles.mark} size={25} />
    </button>
  );
}
