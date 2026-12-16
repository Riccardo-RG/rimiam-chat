import { test, expect } from "./backend-fixture";
import { scan } from "./accessibility-check";
import {
  register,
  fillWorkspaceName,
  openWorkspacePanel,
  joinTestWorkspace,
} from "./helpers";

test("strumenti dello spazio, dal pannello affiancato al telefono", async ({
  page,
  browser,
}) => {
  test.setTimeout(150000);
  const errors: string[] = [];
  page.on("pageerror", (e) => errors.push(e.message));
  await page.setViewportSize({ width: 1440, height: 900 });
  await register(page, "Giulia", `tools-${crypto.randomUUID()}@example.test`);
  const name = "Lancio RIMIAM";
  await fillWorkspaceName(page, name);
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  await expect(page.getByRole("heading", { name, exact: true })).toBeVisible();
  const consent = page.getByRole("button", {
    name: "Accetto la regola d’uso della beta",
  });
  await consent.click();
  await expect(consent).toBeHidden();
  await page.getByRole("button", { name: "Salta", exact: true }).click();
  const second = await browser.newPage();
  try {
    await joinTestWorkspace(page, second, name, "Matteo Blu");
  } finally {
    await second.close();
  }
  const layer = page.locator(".workspace-layer[open]");
  const capture = async (label: string) => {
    await expect(layer).toBeVisible();
    await expect(layer.getByText(/^Caricamento/)).toHaveCount(0);
    await expect(layer.getByText("Verifica…", { exact: true })).toHaveCount(0);
    await page.evaluate(() => document.fonts.ready);
    await page.screenshot({
      path: test.info().outputPath(label + ".png"),
      animations: "disabled",
    });
    await scan(page, label);
    const overflow = await layer
      .locator(".layer-header, .layer-body")
      .evaluateAll((nodes) =>
        nodes.map((el) => el.scrollWidth - el.clientWidth),
      );
    expect.soft(Math.max(...overflow), label).toBeLessThanOrEqual(1);
  };
  for (const width of [1440, 390, 320]) {
    await page.setViewportSize({
      width,
      height: width === 1440 ? 900 : width === 390 ? 844 : 568,
    });
    await page.emulateMedia({ colorScheme: width === 390 ? "dark" : "light" });
    for (const id of [
      "people",
      "goal",
      "context",
      "work",
      "calendar",
      "attention",
      "sources",
      "email",
    ] as const) {
      await openWorkspacePanel(page, id);
      if (id === "people") {
        await expect(
          layer.getByRole("button", {
            name: "Apri il profilo di Matteo Blu",
            exact: true,
          }),
        ).toBeVisible();
        await expect(
          layer.getByRole("button", { name: "Elimina spazio" }),
        ).toBeVisible();
      }
      await capture(`${id}-${width}`);
      if (id === "attention") {
        const rhythm = layer
          .locator("summary")
          .filter({ hasText: "Il ritmo di Emme" });
        await rhythm.click();
        await expect(layer.getByLabel("Preferenza condivisa")).toBeVisible();
        await capture(`rhythm-${width}`);
      }
      if (id === "work") {
        await layer.getByText("Nuovo promemoria", { exact: true }).click();
        await expect(layer.locator("details[open] form").first()).toBeVisible();
        await capture(`reminder-${width}`);
      }
      if (id === "people") {
        await layer
          .getByRole("button", { name: "Invita una persona", exact: true })
          .click();
        await expect(layer.locator("input").first()).toBeVisible();
        await capture(`invite-${width}`);
      }
      if (id === "context") {
        await layer
          .getByRole("button", { name: "Viste dello spazio", exact: true })
          .click();
        await expect(
          layer.getByRole("navigation", { name: "Indice dello spazio" }),
        ).toBeVisible();
        await capture(`tools-${width}`);
      }
      if (id === "goal" && width === 1440) {
        const objective =
          "Pubblicare la prima versione di RIMIAM entro dicembre.";
        await layer
          .getByLabel("Obiettivo dello spazio", { exact: true })
          .fill(objective);
        await layer.getByRole("button", { name: "Imposta obiettivo" }).click();
        await expect(
          layer.getByRole("heading", { name: objective, exact: true }),
        ).toBeFocused();
        await capture("goal-saved-1440");
      }
      await page.keyboard.press("Escape");
      await expect(layer).toBeHidden();
      const drawer = page.getByRole("dialog", { name: "Menu di navigazione" });
      if (await drawer.isVisible())
        await drawer
          .getByRole("button", { name: "Chiudi navigazione" })
          .click();
    }
  }
  expect(errors).toEqual([]);
});

test("agenda personale, filtri e creazione su telefono e tablet", async ({
  page,
}) => {
  await register(page, "Giulia", `agenda-${crypto.randomUUID()}@example.test`);
  await page
    .getByRole("button", { name: "Accetto la regola d’uso della beta" })
    .click();
  await page.getByRole("button", { name: "Salta", exact: true }).click();
  const agenda = page.getByRole("region", { name: "Agenda personale" });
  for (const width of [320, 390, 768]) {
    await page.setViewportSize({ width, height: width === 320 ? 568 : 844 });
    await page.emulateMedia({ colorScheme: width === 320 ? "dark" : "light" });
    const action = agenda.getByRole("button", { name: "Nuovo promemoria" });
    await action.click();
    await expect(action).toHaveAttribute("aria-expanded", "true");
    await expect(agenda.getByLabel("Destinazione")).toHaveValue("");
    await agenda
      .getByLabel("Cosa ricordare")
      .fill("Rivedere le note di lancio");
    await scan(page, `Agenda ${width}`);
    for (const select of await agenda.locator("select:visible").all())
      expect((await select.boundingBox())!.height).toBeGreaterThanOrEqual(44);
    await agenda.screenshot({
      path: test.info().outputPath(`agenda-${width}.png`),
      animations: "disabled",
    });
    await agenda.getByRole("button", { name: "Annulla", exact: true }).click();
    await expect(action).toHaveAttribute("aria-expanded", "false");
  }
});
