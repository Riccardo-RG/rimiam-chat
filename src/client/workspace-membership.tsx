"use client";
import type { Snapshot } from "../contracts/web-snapshot";
import { useUiLanguage } from "./ui-language";

type Choice = { type: "member.leave" | "workspace.delete"; confirmed: true };
export function WorkspaceMembership({
  workspace,
  busy,
  submit,
}: {
  workspace: Snapshot["workspace"];
  busy: boolean;
  submit: (command: Choice) => void;
}) {
  const { t } = useUiLanguage();
  if (workspace.personal) return null;
  function confirm(type: Choice["type"]) {
    const copy =
      type === "member.leave"
        ? "Lasciare «{0}»? Gli altri partecipanti potranno continuare a usarlo."
        : "Eliminare «{0}» per tutti? I partecipanti perderanno l’accesso a chat, file e diario. Gli inviti aperti scadranno.";
    if (window.confirm(t(copy, workspace.name)))
      submit({ type, confirmed: true });
  }
  return (
    <div
      className="space-exit-actions"
      aria-label={t("Gestione dello spazio")}
      role="group"
    >
      <strong>{workspace.name}</strong>
      <button
        type="button"
        className="quiet"
        disabled={busy}
        onClick={() => confirm("member.leave")}
      >
        {t("Lascia lo spazio")}
      </button>
      {workspace.can_delete && (
        <button
          type="button"
          className="quiet danger"
          disabled={busy}
          onClick={() => confirm("workspace.delete")}
        >
          {t("Elimina spazio")}
        </button>
      )}
    </div>
  );
}
