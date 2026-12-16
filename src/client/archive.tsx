import { WorkspaceIcon, type WorkspaceIconName } from "./workspace-icon";
import styles from "./archive.module.css";

export function ArchiveAudience({
  personal,
  children,
}: {
  personal?: boolean;
  children: string;
}) {
  return (
    <p className={styles.audience}>
      {personal ? (
        <svg
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.8"
          strokeLinecap="round"
          aria-hidden="true"
        >
          <path d="M7.5 10V7a4.5 4.5 0 0 1 9 0v3M12 14v2.5" />
          <rect x="4.5" y="10" width="15" height="11" rx="3" />
        </svg>
      ) : (
        <WorkspaceIcon name="people" />
      )}
      {children}
    </p>
  );
}

export function EmptyArchive({
  icon,
  children,
}: {
  icon: WorkspaceIconName;
  children: string;
}) {
  return (
    <p className={styles.empty}>
      <span className={styles.paper} aria-hidden="true">
        <WorkspaceIcon name={icon} />
      </span>
      {children}
    </p>
  );
}
