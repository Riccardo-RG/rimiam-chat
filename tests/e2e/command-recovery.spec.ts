import { test, expect } from "@playwright/test";
import {
  composerDelivery,
  fillWorkspaceName,
  openMessageComposer,
  register,
  reloadWithSession,
  typeNewDraft,
} from "./helpers";

test("switching spaces during a slow read keeps each draft and recipient in its own space", async ({
  page,
}) => {
  await register(page, "Ada", `switch-${crypto.randomUUID()}@example.test`);
  const first = "Redazione";
  const second = "Progetto";
  const rail = page.getByRole("navigation", {
    name: "I tuoi spazi",
    exact: true,
  });
  const open = (name: string) =>
    rail.getByRole("button", { name, exact: true }).click();
  const editor = page.getByRole("textbox", { name: "Messaggio", exact: true });
  const { submit: send, choose } = composerDelivery(page);
  const sent: string[] = [];
  page.on("request", (request) => {
    if (
      request.method() === "POST" &&
      request.url().endsWith("/commands") &&
      ["message.send", "message.sendGroup"].includes(
        request.postDataJSON().command?.type,
      )
    )
      sent.push(request.url());
  });
  await fillWorkspaceName(page, first);
  await page
    .getByLabel("Modello o agente dello spazio")
    .selectOption("test-agent");
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  await choose("Coinvolgi Emme");
  const firstId = new URL(page.url()).searchParams.get("workspace");
  expect(firstId).toBeTruthy();
  const question = "Puoi verificare la copertina?";
  await typeNewDraft(editor, question);
  await expect(send).toHaveAccessibleName("Coinvolgi Emme");

  await page
    .getByRole("button", { name: "Apri il modulo per creare uno spazio" })
    .click();
  await fillWorkspaceName(page, second);
  await page
    .getByLabel("Modello o agente dello spazio")
    .selectOption("test-agent");
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  await expect(editor).toHaveValue("");
  await expect(send).toHaveAccessibleName("Invia");
  const note = "Emme è disponibile oggi?";
  await typeNewDraft(editor, note);
  await expect(send).toHaveAccessibleName("Coinvolgi Emme");
  await choose("Invia");
  await expect(editor).toHaveValue(note);

  // Hold a real response until the user has already returned to the other space.
  const release = Promise.withResolvers<void>();
  const delayed = `**/api/workspaces/${firstId}`;
  await page.route(delayed, async (route) => {
    const response = await route.fetch();
    await release.promise;
    await route.fulfill({ response });
  });
  try {
    const loading = page.waitForRequest(delayed);
    await open(first);
    await loading;
    await open(second);
    await expect(editor).toHaveValue(note);
  } finally {
    release.resolve();
    await page.unrouteAll({ behavior: "wait" });
  }
  await expect(
    page.getByRole("heading", { name: second, exact: true }),
  ).toBeVisible();
  await expect(editor).toHaveValue(note);
  await expect(send).toHaveAccessibleName("Invia");
  await open(first);
  await expect(editor).toHaveValue(question);
  await expect(send).toHaveAccessibleName("Coinvolgi Emme");
  expect(sent).toEqual([]);
});

test("an explicit group send with a lost response survives reload and is recovered without duplication", async ({
  page,
}) => {
  const marker = `Recovery ${Date.now()}`;
  await register(
    page,
    "Recovery browser",
    `journal-${Date.now()}@example.test`,
  );
  await fillWorkspaceName(page, marker);
  await page
    .getByLabel("Modello o agente dello spazio")
    .selectOption("test-agent");
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  await expect(
    page.getByRole("heading", { name: marker, exact: true }),
  ).toBeVisible();
  const w = new URL(page.url()).searchParams.get("workspace")!;
  const draft = "Emme è disponibile oggi?";
  let commandId = "";
  let committed = false;
  await page.route(
    `**/api/v1/workspaces/${w}/commands`,
    async (route) => {
      commandId = route.request().postDataJSON().commandId;
      expect(route.request().postDataJSON().command).toMatchObject({
        type: "message.sendGroup",
        content: draft,
      });
      const response = await route.fetch(); // actual server commit
      expect(response.ok()).toBeTruthy();
      committed = true;
      await route.abort("failed"); // client never receives the receipt
    },
    { times: 1 },
  );
  const composer = await openMessageComposer(page);
  const { submit: send, choose } = composerDelivery(page);
  await typeNewDraft(composer, draft);
  await expect(send).toHaveAccessibleName("Coinvolgi Emme");
  await choose("Invia");
  await expect(send).toHaveAccessibleName("Invia");
  await send.click();
  await expect(
    page.getByRole("region", { name: "Operazioni da verificare" }),
  ).toBeVisible();
  await expect.poll(() => committed).toBe(true);
  await reloadWithSession(page);
  await expect(composer).toHaveValue(draft);
  await expect(send).toHaveAccessibleName("Invia");
  const pending = page.getByRole("region", {
    name: "Operazioni da verificare",
  });
  await expect(pending).toBeVisible();
  await page.setViewportSize({ width: 360, height: 640 });
  const check = pending.getByRole("button", {
    name: "Verifica esito",
    exact: true,
  });
  await expect(check).toBeInViewport({ ratio: 0.9 });
  await page.context().setOffline(true);
  const gate = page.getByRole("dialog", { name: "Connessione da verificare" });
  await expect(gate).toContainText("Invio da verificare.");
  await expect(gate).not.toContainText("La bozza resta");
  await page.context().setOffline(false);
  await expect(gate).toBeHidden();
  await expect(composer).toHaveValue(draft);
  await pending
    .getByRole("button", { name: "Verifica esito", exact: true })
    .click();
  await expect(pending).not.toBeVisible();
  await expect(composer).toHaveValue("");
  expect(
    (
      await page.request.get(`/api/v1/workspaces/${w}/receipts/${commandId}`)
    ).status(),
  ).toBe(200);
  const snapshot = await (
    await page.request.get(`/api/workspaces/${w}`)
  ).json();
  expect(
    snapshot.messages.filter((m: { content: string }) => m.content === draft),
  ).toHaveLength(1);
});

test("same-page chat recovery clears only its confirmed draft and retries the original send", async ({
  page,
}) => {
  const workspace = `Bozze ${crypto.randomUUID()}`;
  await register(
    page,
    "Recovery chat",
    `recovery-${crypto.randomUUID()}@example.test`,
  );
  await fillWorkspaceName(page, workspace);
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  await expect(
    page.getByRole("heading", { name: workspace, exact: true }),
  ).toBeVisible();
  const w = new URL(page.url()).searchParams.get("workspace")!;
  const commandsPath = `/api/v1/workspaces/${w}/commands`;
  const pending = page.getByRole("region", {
    name: "Operazioni da verificare",
  });
  const verify = pending.getByRole("button", {
    name: "Verifica esito",
    exact: true,
  });
  const editor = page.locator("#message");
  const send = page.getByRole("button", { name: "Invia", exact: true });
  async function loseReceipt(text: string, previous = "") {
    let id = "";
    const releaseResponse = Promise.withResolvers<void>();
    await page.route(
      `**${commandsPath}`,
      async (route) => {
        id = route.request().postDataJSON().commandId;
        expect((await route.fetch()).ok()).toBe(true);
        await releaseResponse.promise;
        await route.abort("failed");
      },
      { times: 1 },
    );
    if (!(await editor.isVisible())) await openMessageComposer(page);
    if (previous) {
      await expect(editor).toHaveValue(previous);
      await editor.selectText();
      await editor.press("Backspace");
    }
    await typeNewDraft(editor, text);
    try {
      // The reminder can disappear while the preceding recovery is still refreshing.
      await expect(send).toBeEnabled();
      await editor.press("Enter");
      await expect.poll(() => id).not.toBe("");
      await expect(
        page.getByRole("button", { name: "Invio…", exact: true }),
      ).toBeDisabled();
      await expect(pending).toBeHidden();
    } finally {
      releaseResponse.resolve();
    }
    await expect(
      page.locator(".conversation").getByRole("alert").filter({
        hasText:
          "Il messaggio potrebbe essere già arrivato. Usa «Verifica esito».",
      }),
    ).toBeVisible();
    await expect(pending).toBeVisible();
    await expect(editor).toHaveValue(text);
    expect(id).toBeTruthy();
    return id;
  }

  await loseReceipt("Invio senza conferma");
  await verify.click();
  await expect(pending).toBeHidden();
  await expect(editor).toHaveValue("");

  await loseReceipt("Secondo invio senza conferma");
  await editor.fill("Bozza successiva");
  await verify.click();
  await expect(pending).toBeHidden();
  await expect(editor).toHaveValue("Bozza successiva");

  const text = "Invio una volta sola";
  const originalId = await loseReceipt(text, "Bozza successiva");
  const retried = page.waitForRequest(
    (request) =>
      new URL(request.url()).pathname === commandsPath &&
      request.method() === "POST",
  );
  await expect(send).toBeEnabled();
  await editor.press("Enter");
  expect((await retried).postDataJSON().commandId).toBe(originalId);
  await expect(pending).toBeHidden();
  await expect(editor).toHaveValue("");
  const snapshot = await (
    await page.request.get(`/api/workspaces/${w}`)
  ).json();
  expect(
    snapshot.messages.filter((m: { content: string }) => m.content === text),
  ).toHaveLength(1);
});
