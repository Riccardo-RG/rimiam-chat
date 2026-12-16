import type { ComponentPropsWithoutRef } from "react";
import { WorkspaceIcon, type WorkspaceIconName } from "./workspace-icon";
import styles from "./tool-summary.module.css";

/** Keep the native details/summary keyboard and expanded-state semantics. */
export function ToolSummary({
  icon,
  children,
  ...props
}: ComponentPropsWithoutRef<"summary"> & { icon: WorkspaceIconName }) {
  return (
    <summary {...props} className={styles.summary}>
      <WorkspaceIcon name={icon} className={styles.mark} />
      {children}
      <WorkspaceIcon name="chevron" className={styles.chevron} />
    </summary>
  );
}
