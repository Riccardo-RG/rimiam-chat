import { expect, test, type Locator } from "@playwright/test";
import { scan } from "./accessibility-check";
import { openWithSession, openWorkspacePanel, register } from "./helpers";

test("shared collections and journal entries retain their actions, audience and dates on narrow screens", async ({
  page,
}, info) => {
  const errors: string[] = [];
  page.on("pageerror", (error) => errors.push(error.message));
  await register(page, "Giulia", crypto.randomUUID() + "@example.test");
  const headers = { Origin: new URL(page.url()).origin };
  const response = await page.request.post("/api/v1/workspaces", {
    headers,
    data: { name: "Lancio RIMIAM", commandId: crypto.randomUUID() },
  });
  expect(response.ok()).toBe(true);
  const { id } = await response.json();
  for (const command of [
    {
      type: "document.upload",
      filename: "Scaletta presentazione.txt",
      bytesBase64: Buffer.from("Introduzione").toString("base64"),
    },
    {
      type: "message.sendGroup",
      content:
        "Pagina condivisa: https://example.org/materiali/identità-visiva",
    },
    {
      type: "document.upload",
      filename: "Note di rilascio.txt",
      bytesBase64: Buffer.from("Diario personale").toString("base64"),
    },
  ]) {
    const receipt = await page.request.post(
      "/api/v1/workspaces/" + id + "/commands",
      {
        headers,
        data: { commandId: crypto.randomUUID(), command },
      },
    );
    expect(receipt.ok()).toBe(true);
  }
  await openWithSession(page, "/?workspace=" + id);
  const check = async (label: string, panel: Locator) => {
    for (const width of [1440, 390, 320]) {
      await page.setViewportSize({ width, height: width === 1440 ? 900 : 844 });
      const wide = width === 1440 && label === "condivisi";
      if (wide) await panel.getByRole("button", { name: "Allarga" }).click();
      await page.mouse.move(0, 0);
      for (const colorScheme of ["dark", "light"] as const) {
        await page.emulateMedia({ colorScheme });
        const key = label + "-" + width + "-" + colorScheme;
        const body = panel.locator(".layer-body");
        await expect(body).toBeVisible();
        await body.evaluate((el) => {
          el.scrollTop = 0;
        });
        await panel.screenshot({
          path: info.outputPath(key + ".png"),
          animations: "disabled",
        });
        expect(
          await body.evaluate((el) => el.scrollWidth - el.clientWidth),
        ).toBeLessThanOrEqual(1);
        if (width === 390) await scan(page, key);
      }
      if (wide) await panel.getByRole("button", { name: "Riduci" }).click();
    }
  };
  await openWorkspacePanel(page, "artifacts", { dock: false });
  const files = page.getByRole("dialog", { name: "Condivisi", exact: true });
  const favorite = files.getByRole("button", {
    name: "Aggiungi ai preferiti Note di rilascio.txt",
  });
  await favorite.click();
  await expect(
    files.getByRole("button", {
      name: "Rimuovi dai preferiti Note di rilascio.txt",
    }),
  ).toBeVisible();
  await expect(
    files.getByText("File, foto e link dalla chat dello spazio."),
  ).toBeVisible();
  await expect(files.getByRole("listitem")).toHaveCount(3);
  await check("condivisi", files);
  const filters = files.getByRole("button", { name: /^Filtri/ });
  await filters.click();
  await files
    .getByRole("combobox", { name: "Data di condivisione" })
    .selectOption("range");
  await files
    .getByRole("combobox", { name: "Tipo", exact: true })
    .selectOption("Collegamento");
  await expect(files.getByRole("listitem")).toHaveCount(1);
  await expect(files.getByRole("link", { name: /example.org/ })).toBeVisible();
  await expect(filters).toContainText("2");
  for (const select of await files.getByRole("combobox").all()) {
    expect(
      await select.evaluate(
        (element) => element.getBoundingClientRect().height,
      ),
    ).toBeGreaterThanOrEqual(44);
  }
  await files.screenshot({ path: info.outputPath("filtri-320.png") });
  expect(
    await files
      .locator(".layer-body")
      .evaluate((el) => el.scrollWidth - el.clientWidth),
  ).toBeLessThanOrEqual(1);
  await filters.click();
  await files.getByRole("button", { name: "Media", exact: true }).click();
  await expect(files.getByText("Nessun risultato.")).toBeVisible();
  await files.getByRole("button", { name: "Azzera filtri" }).click();
  await expect(files.getByRole("searchbox")).toBeFocused();
  await expect(
    files.getByText("Le foto condivise appariranno qui."),
  ).toBeVisible();
  await files.screenshot({ path: info.outputPath("media-vuoto-320.png") });
  await openWorkspacePanel(page, "diary", { dock: false });
  const diary = page.getByRole("dialog", { name: "Diario", exact: true });
  await expect(
    diary.getByText("Note visibili ai partecipanti dello spazio."),
  ).toBeVisible();
  await expect(diary.getByText("Nessuna nota nel diario.")).toBeVisible();
  await diary.screenshot({ path: info.outputPath("diario-vuoto-320.png") });
  for (const body of [
    "Portiamo in riunione anche le proposte di Matteo per il prossimo aggiornamento.",
    "Per il lancio abbiamo scelto una demo breve. Apriamo la chat e salviamo una nota nel Diario.",
  ]) {
    await diary.getByRole("button", { name: "Aggiungi nota" }).click();
    await diary.getByRole("textbox", { name: "Testo della nota" }).fill(body);
    await diary.getByRole("button", { name: "Salva nota" }).click();
    await expect(diary.getByText(body)).toBeVisible();
  }
  await diary
    .getByRole("button", { name: "Aggiungi al contesto" })
    .first()
    .click();
  await expect(
    diary.getByRole("button", { name: "Rimuovi dal contesto" }),
  ).toBeVisible();
  await expect(diary.getByRole("switch")).not.toBeChecked();
  await check("diario", diary);
  expect(errors).toEqual([]);
});
