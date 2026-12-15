import { expect, test } from "@playwright/test";
import {
  register,
  openWithSession,
  joinTestWorkspace,
  openWorkspacePanel,
} from "./helpers";

test("the creator can cancel or confirm removal for everyone; an invited member sees leave", async ({
  page,
  browser,
}) => {
  test.setTimeout(180000);
  await register(page, "Ada", `owner-${crypto.randomUUID()}@example.test`);
  const name = "Spazio di prova da eliminare";
  const origin = new URL(page.url()).origin;
  const created = await page.request.post("/api/v1/workspaces", {
    headers: { Origin: origin },
    data: { name, commandId: crypto.randomUUID() },
  });
  expect(created.ok()).toBe(true);
  const { id } = await created.json();
  await openWithSession(page, "/?workspace=" + id);
  const guest = await browser.newContext({
    locale: "it-IT",
    baseURL: origin,
    viewport: { width: 375, height: 667 },
  });
  try {
    const member = await guest.newPage();
    await joinTestWorkspace(page, member, name, "Gio");
    await member
      .getByRole("heading", { name, exact: true })
      .getByRole("button")
      .click();
    await expect(
      member.getByRole("button", { name: "Lascia lo spazio", exact: true }),
    ).toBeVisible();
    await expect(
      member.getByRole("button", { name: "Elimina spazio", exact: true }),
    ).toHaveCount(0);
    await openWorkspacePanel(page, "people", { dock: false });
    const remove = page.getByRole("button", {
      name: "Elimina spazio",
      exact: true,
    });
    page.once("dialog", (dialog) => {
      expect(dialog.message()).toContain(name);
      return dialog.dismiss();
    });
    await remove.click();
    await expect(remove).toBeVisible();
    page.once("dialog", (dialog) => dialog.accept());
    await remove.click();
    await expect(
      page.getByRole("heading", { name: "I tuoi spazi", exact: true }),
    ).toBeVisible();
    const snapshot = await member.request.get(
      "/api/v1/workspaces/" + id + "/workspace",
    );
    expect(snapshot.status()).toBe(403);
  } finally {
    await guest.close();
  }
});

test("visible Menu on a narrow Home opens the personal diary and both paths show the same notes", async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 700 });
  await register(page, "Ada", `menu-${crypto.randomUUID()}@example.test`);
  const menu = page.getByRole("button", {
    name: "Apri menu di navigazione",
    exact: true,
  });
  await expect(menu).toHaveText("Menu");
  const heading = page.getByRole("heading", {
    name: "I tuoi spazi",
    exact: true,
  });
  const titleFits = await heading.evaluate(
    (h) => h.clientHeight <= parseFloat(getComputedStyle(h).lineHeight) + 1,
  );
  expect(titleFits).toBe(true);
  await expect(
    page
      .getByRole("button", { name: "Crea un nuovo spazio" })
      .getByText("Crea", { exact: true }),
  ).toBeVisible();
  await expect(menu).toHaveAttribute("aria-expanded", "false");
  await menu.click();
  const diaryLink = page
    .getByRole("navigation", { name: "Navigazione personale" })
    .getByRole("button", { name: "Diario personale" });
  await diaryLink.click();
  await expect(
    page.getByRole("heading", { level: 1, name: "Diario personale" }),
  ).toBeVisible();
  const diary = page.getByRole("region", { name: "Diario personale" });
  await diary.getByRole("button", { name: "Aggiungi nota" }).click();
  await diary
    .getByRole("textbox", { name: "Testo della nota" })
    .fill("Nota dalla navigazione");
  await diary.getByRole("button", { name: "Salva nota" }).click();
  await expect(diary.getByText("Nota dalla navigazione")).toBeVisible();
  const tabs = page.getByRole("navigation", { name: "Utility personali" });
  await tabs.getByRole("button", { name: "Tu ed Emme" }).click();
  await expect(
    page.getByRole("heading", { name: "Tu ed Emme", exact: true }),
  ).toBeVisible();
  await tabs.getByRole("button", { name: "Diario", exact: true }).click();
  await expect(diary.getByText("Nota dalla navigazione")).toBeVisible();
  expect(
    await page.evaluate(() => document.documentElement.scrollWidth),
  ).toBeLessThanOrEqual(320);
});
