import { expect, test } from "@playwright/test";
import { scan } from "./accessibility-check";
import { openWithSession, openWorkspacePanel, register } from "./helpers";

test.use({ viewport: { width: 375, height: 667 }, hasTouch: true });

test("a message becomes a private or explicitly shared journal note without copying its text", async ({
  page,
}) => {
  test.setTimeout(150_000);
  const errors: string[] = [];
  page.on("pageerror", (err) => errors.push(err.message));
  await register(page, "Ada", crypto.randomUUID() + "@example.test");
  const headers = { Origin: new URL(page.url()).origin };
  const name = "Piano editoriale";
  const create = await page.request.post("/api/v1/workspaces", {
    headers,
    data: { name, commandId: crypto.randomUUID() },
  });
  expect(create.ok()).toBe(true);
  const { id: space } = await create.json();
  const text = "Testo originale della conversazione";
  const created = await page.request.post(
    "/api/workspaces/" + space + "/commands",
    {
      headers,
      data: {
        commandId: crypto.randomUUID(),
        command: { type: "message.sendGroup", content: text },
      },
    },
  );
  expect(created.ok()).toBe(true);
  const { messageId } = await created.json();
  await openWithSession(page, "/?workspace=" + space);
  const source = page.locator("#source-" + messageId);
  const saveButton = source.getByRole("button", { name: "Salva nel Diario" });
  const dialog = page.getByRole("dialog", { name: "Salva nel Diario" });
  const select = dialog.getByRole("combobox");
  const body = dialog.getByRole("textbox", { name: "Testo della nota" });
  const save = dialog.getByRole("button", { name: "Salva nota" });
  const launch = async () => {
    await source.getByLabel(/Opzioni del messaggio/).tap();
    await saveButton.tap();
    await expect(select).toHaveValue("personal");
    await expect(body).toHaveValue("");
    await expect(dialog).not.toContainText(text);
    await expect(save).toBeDisabled();
  };
  await launch();
  await dialog.getByRole("button", { name: "Annulla" }).tap();
  await expect(saveButton).toBeFocused();
  await saveButton.tap();
  const personalBody = "Preparare i titoli";
  await body.fill(personalBody);
  await expect(save).toBeEnabled();
  expect(await dialog.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(
    true,
  );
  if (["start", "build"].includes(process.env.MIRIAM_E2E_SERVER ?? ""))
    await scan(page, "Nota personale da un messaggio");
  if (process.env.RIMIAM_CAPTURE)
    await page.screenshot({
      path: test.info().outputPath("salva-nel-diario.png"),
      animations: "disabled",
    });
  let lost = false;
  const attempts: string[] = [];
  await page.route("**/diary", async (route) => {
    if (route.request().method() !== "POST") return route.continue();
    attempts.push(route.request().postDataJSON().id);
    if (lost) return route.continue();
    const response = await route.fetch();
    expect(response.ok()).toBe(true);
    lost = true;
    await route.abort();
  });
  await save.tap();
  await expect(dialog.getByRole("alert")).toContainText(
    "Salvataggio da verificare",
  );
  await expect(select).toBeDisabled();
  page.once("dialog", async (warning) => {
    expect(warning.message()).toContain("La nota potrebbe essere già salvata");
    await warning.dismiss();
  });
  await dialog.getByRole("button", { name: "Annulla" }).tap();
  await expect(body).toHaveValue(personalBody);
  await dialog.getByRole("button", { name: "Riprova" }).tap();
  await expect(dialog).toHaveCount(0);
  expect(attempts).toHaveLength(2);
  expect(attempts[1]).toBe(attempts[0]);
  await page.unroute("**/diary");
  const { user } = await (
    await page.request.get("/api/auth/get-session")
  ).json();
  const archive = await page.request.post("/api/v1/personal-space", {
    headers,
    data: { expectedActorId: user.id },
  });
  const { id: personal } = await archive.json();
  await openWithSession(page, "/?workspace=" + personal + "&utility=diary");
  const personalDiary = page.getByRole("region", { name: "Diario personale" });
  await expect(personalDiary.getByRole("listitem")).toHaveCount(1);
  await expect(personalDiary).toContainText(personalBody);
  await expect(personalDiary).not.toContainText(text);
  await personalDiary.getByRole("button", { name: "Vai al messaggio" }).tap();
  await expect(source).toBeFocused();
  await launch();
  await select.selectOption("space");
  await expect(dialog).toContainText(name);
  const note = "Confermare le revisioni";
  await body.fill(note);
  await expect(save).toBeEnabled();
  const url = "/api/v1/workspaces/" + space + "/diary";
  const state = await page.request.post(url, {
    headers,
    data: {
      expectedActorId: user.id,
      action: "link",
      linked: true,
      expectedVersion: 0,
    },
  });
  expect(state.ok()).toBe(true);
  await save.tap();
  await expect(dialog.getByRole("alert")).toContainText(
    "Le impostazioni del diario sono cambiate",
  );
  await expect(dialog).toContainText(
    "L’assistente potrà consultare anche la tua nota",
  );
  await expect(body).toHaveValue(note);
  if (["start", "build"].includes(process.env.MIRIAM_E2E_SERVER ?? ""))
    await scan(page, "Nota condivisa dopo la modifica del contesto");
  await save.tap();
  await expect(dialog).toHaveCount(0);
  await openWithSession(page, "/?workspace=" + space + "&panel=diary");
  const spaceDiary = page.getByRole("region", { name: "Diario dello spazio" });
  await expect(spaceDiary.getByRole("listitem")).toHaveCount(1);
  await expect(spaceDiary).toContainText(note);
  await expect(spaceDiary).not.toContainText(personalBody);
  await expect(spaceDiary).not.toContainText(text);
  await spaceDiary.getByRole("button", { name: "Vai al messaggio" }).tap();
  await expect(source).toBeFocused();
  await page.setViewportSize({ width: 1440, height: 900 });
  await openWorkspacePanel(page, "diary");
  await expect(spaceDiary).toContainText(note);
  await spaceDiary.getByRole("button", { name: "Aggiungi nota" }).click();
  const draft = spaceDiary.getByRole("textbox", { name: "Testo della nota" });
  await draft.fill("Bozza da conservare");
  if (!(await saveButton.isVisible()))
    await source.getByLabel(/Opzioni del messaggio/).click();
  await saveButton.click();
  await select.selectOption("space");
  await body.fill("Seconda nota dal messaggio");
  await save.click();
  await expect(dialog).toHaveCount(0);
  await expect(spaceDiary).toContainText("Seconda nota dal messaggio");
  await expect(draft).toHaveValue("Bozza da conservare");
  await saveButton.click();
  await body.fill("Appunto in corso");
  await expect(save).toBeEnabled();
  const removed = await page.request.post(
    "/api/workspaces/" + space + "/commands",
    {
      headers,
      data: {
        commandId: crypto.randomUUID(),
        command: { type: "message.delete", messageId, confirmed: true },
      },
    },
  );
  expect(removed.ok()).toBe(true);
  await save.click();
  await expect(dialog.getByRole("alert")).toContainText(
    "Il messaggio originale non è più disponibile",
  );
  await expect(save).toBeDisabled();
  await expect(body).toHaveValue("Appunto in corso");
  await dialog.getByRole("button", { name: "Annulla" }).click();
  await expect(draft).toHaveValue("Bozza da conservare");
  expect(errors).toEqual([]);
});
