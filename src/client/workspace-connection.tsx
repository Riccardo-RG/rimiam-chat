"use client";
import { useUiLanguage } from "./ui-language";
import type { WorkspaceConnection } from "./workspace-sync";

export function WorkspaceConnectionNotice({
  state,
  retry,
}: {
  state: WorkspaceConnection;
  retry: () => void;
}) {
  const { t: uiText } = useUiLanguage();
  if (state === "live" || state === "loading") return null;
  return (
    <div className="connection-notice" data-state={state}>
      <p role="status">
        {state === "offline"
          ? uiText("Sei offline. La bozza resta qui.")
          : state === "reconnecting"
            ? uiText("Riconnessione agli aggiornamenti…")
            : uiText("Non riesco ad aggiornare lo spazio.")}
      </p>
      {state !== "offline" && (
        <button type="button" className="quiet" onClick={retry}>
          {uiText("Aggiorna lo spazio")}
        </button>
      )}
    </div>
  );
}
