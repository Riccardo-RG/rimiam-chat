import { devices, expect, test } from "@playwright/test";
import { register } from "./helpers";

test.use({
  contextOptions: async ({ browserName }, provideOptions) => {
    await provideOptions(
      browserName === "webkit" ? devices["iPhone 13 Pro"] : {},
    );
  },
});

test("the four personal destinations stay aligned and tappable in chat and diary", async ({
  page,
}, info) => {
  await register(page, "Ada", crypto.randomUUID() + "@example.test");
  await page
    .getByRole("region", { name: "Personale", exact: true })
    .getByRole("button", { name: "Diario", exact: true })
    .click();
  const nav = page.getByRole("navigation", { name: "Utility personali" });
  const tabs = nav.getByRole("button");
  await expect(tabs).toHaveCount(4);
  for (const screen of ["Diario", "Tu ed Emme"]) {
    if (screen === "Tu ed Emme")
      await nav.getByRole("button", { name: screen, exact: true }).click();
    const heading = page.getByRole("heading", {
      name: screen === "Diario" ? "Diario personale" : screen,
      exact: true,
    });
    await expect(heading).toBeVisible();
    await expect(
      nav.getByRole("button", { name: screen, exact: true }),
    ).toHaveAttribute("aria-current", "page");
    for (const width of [320, 375, 430, 600, 768, 1280]) {
      await page.setViewportSize({ width, height: width < 400 ? 667 : 900 });
      await page.emulateMedia({
        colorScheme: width === 375 || width === 768 ? "dark" : "light",
      });
      await page.evaluate(() => document.fonts.ready);
      // Changing viewport across the rail breakpoint also changes the shell in React.
      await expect(async () => {
        const measures = await tabs.evaluateAll((items) =>
          items.map((item) => {
            const { top, width, height } = item.getBoundingClientRect();
            return {
              top: Math.round(top),
              width,
              height,
              overflow: item.scrollWidth > item.clientWidth + 1,
            };
          }),
        );
        expect(
          measures.every((m) => m.width >= 44 && m.height >= 44 && !m.overflow),
          JSON.stringify({ screen, width, measures }),
        ).toBe(true);
        const rows = new Set(measures.map((m) => m.top));
        expect(
          rows.size,
          JSON.stringify({ screen, width, measures }),
        ).toBeLessThanOrEqual(width < 350 ? 2 : 1);
        for (const top of rows)
          expect(
            measures.filter((m) => m.top === top).length,
          ).toBeGreaterThanOrEqual(2);
        expect(
          await page.evaluate(() => document.documentElement.scrollWidth),
        ).toBeLessThanOrEqual(width + 1);
      }).toPass({ timeout: 3000 });
      await expect(heading).toHaveCSS("outline-style", "none");
      if (screen === "Tu ed Emme") {
        const newChat = page.getByRole("button", {
          name: "Nuova conversazione",
          exact: true,
        });
        await expect(newChat).toBeVisible();
        const rows = await newChat.evaluate((el) =>
          Array.from(el.parentElement!.children, (button) => {
            const rect = button.getBoundingClientRect();
            return {
              height: rect.height,
              overflow: button.scrollWidth - button.clientWidth,
            };
          }),
        );
        for (const row of rows) {
          expect(row.overflow).toBeLessThanOrEqual(1);
          expect(row.height).toBeGreaterThanOrEqual(44);
          expect(row.height).toBeLessThanOrEqual(68);
        }
      }
      if ([320, 375, 768, 1280].includes(width)) {
        const path = info.outputPath(screen + "-" + width + ".png");
        await page.screenshot({ path, animations: "disabled", scale: "css" });
        await info.attach(screen + " " + width, {
          path,
          contentType: "image/png",
        });
      }
    }
  }
});

test("Home opens isolated personal documents, scheduled reminders and a solo conversation", async ({
  page,
  browser,
}, info) => {
  const other = await browser.newPage();
  const serverErrors: string[] = [];
  for (const client of [page, other])
    client.on("response", (response) => {
      const { pathname } = new URL(response.url());
      if (pathname.startsWith("/api/") && response.status() >= 500)
        serverErrors.push(response.status() + " " + pathname);
    });
  try {
    const id = crypto.randomUUID();
    await register(page, "Anna", "utilities-a-" + id + "@example.test");
    await register(other, "Leo", "utilities-b-" + id + "@example.test");
    const home = page.getByRole("region", { name: "Personale", exact: true });
    expect(
      await (await page.request.get("/api/v1/personal-space")).json(),
    ).toEqual({ id: null, reminders: [] });
    await home.getByRole("button", { name: "Documenti", exact: true }).click();
    const docs = page.getByRole("region", {
      name: "Documenti personali",
      exact: true,
    });
    await expect(docs).toBeVisible();
    const back = page.getByRole("button", {
      name: "Torna a tutti gli spazi",
      exact: true,
    });
    for (const width of [390, 600, 1280]) {
      await page.setViewportSize({ width, height: 844 });
      await expect(back).toBeInViewport({ ratio: 1 });
      const aligned = await back.evaluate((button) => {
        const hit = button.getBoundingClientRect();
        const icon = button.querySelector("svg")!.getBoundingClientRect();
        return (
          hit.height >= 44 &&
          icon.width > 0 &&
          Math.abs(hit.top + hit.height / 2 - icon.top - icon.height / 2) <= 2
        );
      });
      expect(aligned).toBe(true);
    }
    const personalId = new URL(page.url()).searchParams.get("workspace")!;
    await docs.getByRole("button", { name: "Nuova nota", exact: true }).click();
    const privateNote = "Appunti miei: primo colloquio";
    await docs
      .getByRole("textbox", { name: "Testo della nota", exact: true })
      .fill(privateNote);
    await docs
      .getByRole("button", { name: /^(?:Salva|Condividi) nota$/ })
      .click();
    await docs.getByRole("button", { name: /Apri Appunti miei/ }).click();
    const preview = page.getByRole("dialog", { name: /Appunti miei/ });
    const original = await preview
      .getByRole("link", { name: "Scarica originale" })
      .getAttribute("href");
    expect((await other.request.get(original!)).status()).toBe(403);
    await preview.getByRole("button", { name: "Chiudi", exact: true }).click();
    const navigation = page.getByRole("navigation", {
      name: "Utility personali",
    });
    await navigation
      .getByRole("button", { name: "Promemoria", exact: true })
      .click();
    const reminders = page.getByRole("region", {
      name: "Promemoria personali",
    });
    await reminders.getByText("Nuovo promemoria", { exact: true }).click();
    const reminder = "Rileggi il preventivo personale";
    await reminders.getByLabel("Cosa vuoi ricordare?").fill(reminder);
    const time = reminders.locator('input[type="datetime-local"]');
    await time.fill("2034-10-02T09:00");
    await reminders.getByLabel("Ripeti", { exact: true }).selectOption("daily");
    await reminders
      .getByRole("button", { name: "Salva promemoria", exact: true })
      .click();
    await expect(
      reminders.getByText(reminder, { exact: true }).first(),
    ).toBeVisible();
    const reminderRow = reminders.locator("details[data-schedule-id]", {
      hasText: reminder,
    });
    for (const width of [1280, 390]) {
      await page.setViewportSize({ width, height: 844 });
      await expect(reminderRow.locator("summary")).toBeInViewport();
      await info.attach("Promemoria personali " + width, {
        body: await page.screenshot(),
        contentType: "image/png",
      });
    }
    await reminderRow.locator("summary").click();
    await reminderRow
      .getByRole("button", { name: "Modifica promemoria" })
      .click();
    await expect(reminders.getByLabel("Cosa vuoi ricordare?")).toHaveValue(
      reminder,
    );
    await reminders
      .getByRole("button", { name: "Annulla", exact: true })
      .click();
    await expect(page.getByText("Nuova attività", { exact: true })).toHaveCount(
      0,
    );
    await page
      .getByRole("button", { name: "Torna a tutti gli spazi", exact: true })
      .click();
    await expect(home.getByText(reminder, { exact: true })).toBeVisible();
    await home.getByRole("button", { name: "Tu ed Emme", exact: true }).click();
    const msg = "Questa chat è solo mia?";
    await page
      .getByRole("textbox", { name: "Messaggio", exact: true })
      .fill(msg);
    await page
      .getByRole("button", { name: "Invia a Emme", exact: true })
      .click();
    const chat = page.getByLabel("Messaggi con Emme", { exact: true });
    await expect(chat).toContainText(msg);
    const reply = chat.getByRole("article", { name: "Emme", exact: true });
    await expect(reply).toContainText(
      "Risposta di prova alla domanda sulla chat.",
    );
    await page.reload();
    await expect(chat).toContainText(msg);
    await expect(reply).toHaveCount(1);
    expect(new URL(page.url()).searchParams.get("workspace")).toBe(personalId);
    expect(
      (await other.request.get("/api/workspaces/" + personalId)).status(),
    ).toBe(403);
    expect(
      await (await other.request.get("/api/v1/personal-space")).json(),
    ).toEqual({ id: null, reminders: [] });
    await expect(other.getByText(reminder)).toHaveCount(0);
    expect(serverErrors).toEqual([]);
  } finally {
    await other.close();
  }
});
