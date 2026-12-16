import { expect, test, type Page } from "@playwright/test";
import {
  openAccountMenu,
  register,
  reloadWithSession,
  joinTestWorkspace,
  openWithSession,
} from "./helpers";

function tour(page: Page) {
  return page.getByRole("region", { name: "Guida a RIMIAM", exact: true });
}

async function expectStep(page: Page, step: number, total: number) {
  await expect(
    tour(page).getByText(`Passaggio ${step} di ${total}`, { exact: true }),
  ).toBeVisible();
  await expect(
    tour(page).getByRole("button", {
      name: step === total ? "Fine" : "Avanti",
      exact: true,
    }),
  ).toBeInViewport();
}

async function next(page: Page) {
  await tour(page).getByRole("button", { name: "Avanti", exact: true }).click();
}

async function back(page: Page) {
  await tour(page)
    .getByRole("button", { name: "Indietro", exact: true })
    .click();
}

async function finishAtSettings(
  page: Page,
  scope: "personal" | "creator" | "member",
  count: number,
) {
  await expectStep(page, count, count);
  const settings = page.getByRole("dialog", {
    name: "Configura Emme",
    exact: true,
  });
  const instructions =
    scope === "personal" ? "Istruzioni personali" : "Istruzioni dello spazio";
  await expect(settings.getByText(instructions, { exact: true })).toBeVisible();
  if (scope === "creator") {
    const field = settings.getByRole("textbox", {
      name: instructions,
      exact: true,
    });
    const draft = "Keep replies brief.";
    await field.fill(draft);
    const prompt = page.waitForEvent("dialog").then(async (dialog) => {
      expect(dialog.type()).toBe("confirm");
      await dialog.dismiss();
    });
    await Promise.all([prompt, back(page)]);
    await expectStep(page, count, count);
    await expect(field).toHaveValue(draft);
  }
  await tour(page).getByRole("button", { name: "Fine", exact: true }).click();
  await expect(tour(page)).toHaveCount(0);
  await expect(settings).toBeVisible();
  const model = settings.getByLabel("Modello o agente", { exact: true });
  if (scope === "member") {
    await expect(model).toBeDisabled();
    await expect(
      settings.getByText("Solo chi ha creato lo spazio può modificarle."),
    ).toBeVisible();
  } else {
    await expect(model).toBeEnabled();
    await expect(
      settings.getByRole("textbox", { name: instructions, exact: true }),
    ).toBeEditable();
    if (scope === "creator")
      await expect(
        settings.getByLabel(instructions, { exact: true }),
      ).toHaveValue("Keep replies brief.");
  }
  const rules = settings.locator("details").filter({
    has: page.locator("summary", { hasText: "Regole fisse di RIMIAM" }),
  });
  await rules.locator("summary").click();
  await expect(rules.locator("pre")).toBeVisible();
}

async function followGroupTour(page: Page, scope: "creator" | "member") {
  const count = scope === "creator" ? 6 : 5;
  if (scope === "creator") await next(page);
  await expectStep(page, count - 4, count);
  await expect(
    page.getByRole("heading", { name: "Conversazione", exact: true }),
  ).toBeVisible();
  await next(page);
  await expectStep(page, count - 3, count);
  const commands = page.getByRole("heading", {
    name: "Comandi della chat",
    exact: true,
  });
  await expect(commands).toBeVisible();
  await expect(
    page.getByText("/contesto", { exact: true }).and(page.locator("dl code")),
  ).toBeVisible();
  await next(page);
  await expectStep(page, count - 2, count);
  const direction = page.getByRole("region", {
    name: "Obiettivo, decisioni e deleghe",
    exact: true,
  });
  await expect(direction).toBeVisible();
  await expect(commands).toBeHidden();
  await next(page);
  await expectStep(page, count - 1, count);
  const shared = page.getByRole("region", {
    name: "File condivisi",
    exact: true,
  });
  await expect(
    shared.getByRole("button", { name: "Allega file", exact: true }),
  ).toBeVisible();
  if (scope === "creator") {
    await back(page);
    await expectStep(page, count - 2, count);
    await expect(direction).toBeVisible();
    await next(page);
    await expect(shared).toBeVisible();
  }
  await next(page);
  await finishAtSettings(page, scope, count);
}

test("skip on the Web persists on native and the guide reopens from the profile", async ({
  page,
  request,
}) => {
  const email = `guide-${crypto.randomUUID()}@example.test`;
  await register(page, "Guida locale", email);
  const start = page.getByRole("button", { name: "Fammi vedere" });
  await expect(start).toHaveCount(0);
  await page
    .getByRole("button", { name: "Accetto la regola d’uso della beta" })
    .click();
  await expect(start).toBeVisible();
  await page.getByRole("button", { name: "Salta", exact: true }).click();
  await expect(start).toHaveCount(0);
  const native = await request.post("/api/v1/native/session", {
    data: { email, password: "Local-test-password-2026!" },
  });
  expect(native.status()).toBe(200);
  const { token } = await native.json();
  const state = await request.get("/api/v1/account-guide", {
    headers: { authorization: `Bearer ${token}` },
  });
  expect(state.status()).toBe(200);
  expect(await state.json()).toMatchObject({ dismissed: true });
  await reloadWithSession(page);
  await openAccountMenu(page);
  await page
    .getByRole("button", { name: "Guida locale Il mio profilo", exact: true })
    .click();
  const profile = page.getByRole("dialog", { name: "Guida locale" });
  await profile.getByRole("button", { name: "Guida a RIMIAM" }).click();
  await expectStep(page, 1, 4);
  await expect(profile).toBeHidden();
  await next(page);
  await expect(
    page.getByRole("textbox", { name: "Messaggio", exact: true }),
  ).toBeVisible();
  await tour(page).getByRole("button", { name: "Chiudi", exact: true }).click();
  await expect(tour(page)).toHaveCount(0);
  await expect(
    page.getByRole("heading", { name: "Tu ed Emme", exact: true }),
  ).toBeVisible();
  await expect(start).toHaveCount(0);
});

test("on an empty mobile Home the guide explores the personal chat, documents and settings", async ({
  page,
}) => {
  await page.setViewportSize({ width: 375, height: 667 });
  await register(
    page,
    "Prima guida",
    `guide-${crypto.randomUUID()}@example.test`,
  );
  await page
    .getByRole("button", { name: "Accetto la regola d’uso della beta" })
    .click();
  await page.getByRole("button", { name: "Fammi vedere" }).click();
  await expectStep(page, 1, 4);
  await expect(
    page.getByRole("heading", { name: "I tuoi spazi", exact: true }),
  ).toBeVisible();
  await next(page);
  await expectStep(page, 2, 4);
  await expect(
    page.getByRole("textbox", { name: "Messaggio", exact: true }),
  ).toBeVisible();
  await next(page);
  await expectStep(page, 3, 4);
  const files = page.getByRole("region", { name: "I tuoi file", exact: true });
  await expect(files).toBeVisible();
  await back(page);
  await expectStep(page, 2, 4);
  await expect(
    page.getByRole("heading", { name: "Tu ed Emme", exact: true }),
  ).toBeVisible();
  await next(page);
  await expect(files).toBeVisible();
  await next(page);
  await finishAtSettings(page, "personal", 4);
});

test("the Home guide walks the selected group and ends in its editable settings", async ({
  page,
}) => {
  await register(
    page,
    "Guida con spazi",
    `guide-${crypto.randomUUID()}@example.test`,
  );
  const origin = new URL(page.url()).origin;
  const rooms = new Map<string, string>();
  for (const name of ["Primo spazio", "Gruppo da esplorare"]) {
    const result = await page.request.post("/api/v1/workspaces", {
      headers: { Origin: origin },
      data: { name, commandId: crypto.randomUUID() },
    });
    expect(result.ok()).toBe(true);
    rooms.set(name, (await result.json()).id);
  }
  await reloadWithSession(page);
  await page
    .getByRole("button", { name: "Accetto la regola d’uso della beta" })
    .click();
  await page.getByRole("button", { name: "Fammi vedere" }).click();
  await page
    .getByLabel("Spazio da esplorare")
    .selectOption({ label: "Gruppo da esplorare" });
  await expectStep(page, 1, 6);
  await followGroupTour(page, "creator");
  expect(new URL(page.url()).searchParams.get("workspace")).toBe(
    rooms.get("Gruppo da esplorare"),
  );
});

test("an invited newcomer finishes the group tour in read-only space settings", async ({
  page,
  browser,
}) => {
  test.setTimeout(180000);
  await register(page, "Ada", `guide-${crypto.randomUUID()}@example.test`);
  const name = "Spazio del tutorial";
  const created = await page.request.post("/api/v1/workspaces", {
    headers: { Origin: new URL(page.url()).origin },
    data: { name, commandId: crypto.randomUUID() },
  });
  expect(created.ok()).toBe(true);
  await openWithSession(page, "/?workspace=" + (await created.json()).id);
  const guest = await browser.newContext({
    locale: "it-IT",
    viewport: { width: 390, height: 844 },
    baseURL: new URL(page.url()).origin,
  });
  try {
    const member = await guest.newPage();
    await joinTestWorkspace(page, member, name, "Gio");
    await member
      .getByRole("button", { name: "Accetto la regola d’uso della beta" })
      .click();
    await member.getByRole("button", { name: "Fammi vedere" }).click();
    await expectStep(member, 1, 5);
    await expect(
      member.getByRole("heading", { name, exact: true }),
    ).toBeVisible();
    await followGroupTour(member, "member");
  } finally {
    await guest.close();
  }
});
