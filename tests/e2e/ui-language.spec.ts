import { expect, test } from "@playwright/test";
import { fillWorkspaceName, openMessageComposer, register } from "./helpers";
test("language changes persist without translating a space or dropping a draft", async ({
  page,
}) => {
  await register(
    page,
    "Alba",
    "locale-" + crypto.randomUUID() + "@example.test",
  );
  await fillWorkspaceName(page, "Aggiungi al messaggio");
  await page
    .getByLabel("Modello o agente dello spazio")
    .selectOption("test-agent");
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  await expect(
    page.getByRole("heading", { name: "Aggiungi al messaggio", exact: true }),
  ).toBeVisible();
  const draft = "Scrivo in italiano. Add this tomorrow.";
  await (await openMessageComposer(page)).fill(draft);
  const menu = page
    .locator("details")
    .filter({ has: page.locator(".account-options") });
  await menu.locator(":scope > summary").click();
  const appearance = menu.locator("details").filter({
    has: page.getByRole("combobox", {
      name: "Lingua",
      exact: true,
      includeHidden: true,
    }),
  });
  if (await appearance.count())
    await appearance.first().locator(":scope > summary").click();
  await page
    .getByRole("combobox", { name: "Lingua", exact: true })
    .selectOption("en");
  await expect(page.locator("html")).toHaveAttribute("lang", "en");
  await expect(
    page.getByRole("heading", { name: "Aggiungi al messaggio", exact: true }),
  ).toBeVisible();
  await page.reload();
  await expect(page.locator("html")).toHaveAttribute("lang", "en");
  await expect(page.locator("#message")).toHaveValue(draft);
  await expect(
    page.getByRole("button", { name: /^(Emme’s activity|Space activity)$/ }),
  ).toBeVisible();
  const form = page.locator(".conversation-composer");
  await expect(form.locator("[data-primary-send]")).toHaveAccessibleName(
    "Send",
  );
  await form
    .getByRole("button", { name: "Choose how to send", exact: true })
    .click();
  await expect(
    page.getByRole("menuitemradio", { name: "Send", exact: true }),
  ).toHaveAttribute("aria-checked", "true");
  await page
    .getByRole("menuitemradio", { name: "Involve Emme", exact: true })
    .click();
  await expect(form.locator("[data-primary-send]")).toHaveAccessibleName(
    "Involve Emme",
  );
  await expect(page.locator("#message")).toHaveValue(draft);
  await page.goto("/account/access?error=access_denied");
  await expect(page.getByRole("main").getByRole("alert")).toContainText(
    "Sign-in cancelled.",
  );
  await page.goto("/beta");
  await expect(page.locator("html")).toHaveAttribute("lang", "en");
  await page
    .getByRole("combobox", { name: "Language", exact: true })
    .selectOption("it");
  await expect(
    page.getByRole("heading", { name: "Regole della beta" }),
  ).toBeVisible();
});

test("an English phone gets English on first visit and can choose Italian before signing in", async ({
  browser,
  baseURL,
}) => {
  const context = await browser.newContext({
    baseURL,
    locale: "en-GB",
    viewport: { width: 320, height: 568 },
  });
  try {
    const page = await context.newPage();
    await page.goto("/");
    await expect(page.locator("html")).toHaveAttribute("lang", "en");
    await expect(
      page.getByText(
        "Achieve goals as a team, talk to people, use AI when you need it, and organize your life and work.",
      ),
    ).toBeVisible();
    await expect(
      page.getByRole("button", { name: "Sign in", exact: true }).first(),
    ).toBeVisible();
    await page
      .getByRole("button", { name: "Show password", exact: true })
      .click();
    await expect(
      page.getByRole("button", { name: "Hide password", exact: true }),
    ).toBeVisible();
    expect(
      await page
        .locator("html")
        .evaluate((el) => el.scrollWidth - el.clientWidth),
    ).toBeLessThanOrEqual(1);
    await page
      .getByRole("combobox", { name: "Language", exact: true })
      .selectOption("it");
    await expect(
      page.getByRole("heading", { name: "Accedi a RIMIAM" }),
    ).toBeVisible();
    await expect(
      page.getByText(
        "Realizza obiettivi in team, parla con le persone, utilizza l'AI quando ti serve, organizza la tua vita e il tuo lavoro.",
      ),
    ).toBeVisible();
    await page.reload();
    await expect(page.locator("html")).toHaveAttribute("lang", "it");
  } finally {
    await context.close();
  }
});
