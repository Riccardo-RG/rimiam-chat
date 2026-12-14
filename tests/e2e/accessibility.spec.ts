import { devices, expect, test, type Page } from "@playwright/test";
import axe from "axe-core";
import {
  fillWorkspaceName,
  openAccountMenu,
  openWorkspacePanel,
  register,
} from "./helpers";

declare global {
  interface Window {
    axe: typeof axe;
  }
}

async function scan(page: Page, screen: string) {
  if (!(await page.evaluate(() => "axe" in window)))
    await page.addScriptTag({ content: axe.source });
  const violations = await page.evaluate(async () => {
    const result = await window.axe.run(document, {
      runOnly: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"],
      rules: { "label-content-name-mismatch": { enabled: true } },
      resultTypes: ["violations"],
    });
    return result.violations.flatMap((rule) =>
      rule.nodes.map((node) => ({
        rule: rule.id,
        element: node.target.join(" "),
        reason: node.failureSummary,
      })),
    );
  });
  expect.soft(violations, screen).toEqual([]);
  expect
    .soft(
      await page.evaluate(
        () =>
          document.documentElement.scrollWidth -
          document.documentElement.clientWidth,
      ),
      `Horizontal page overflow: ${screen}`,
    )
    .toBeLessThanOrEqual(1);
}

for (const device of ["Desktop Chrome", "iPhone SE"] as const) {
  test(`${device} · accessible account, Home, conversation and tools`, async ({
    browser,
    baseURL,
  }) => {
    test.setTimeout(180000);
    test.skip(
      !["build", "start"].includes(process.env.MIRIAM_E2E_SERVER ?? ""),
      "Audit the production UI and its console, without development overlays.",
    );
    const context = await browser.newContext({
      ...devices[device],
      baseURL,
      locale: "it-IT",
      colorScheme: device === "Desktop Chrome" ? "light" : "dark",
    });
    try {
      const page = await context.newPage();
      const errors: string[] = [];
      page.on("pageerror", (error) => errors.push(error.message));
      page.on("response", (response) => {
        if (response.status() >= 500)
          errors.push(
            `HTTP ${response.status()} ${new URL(response.url()).pathname}`,
          );
      });
      page.on("console", (entry) => {
        if (entry.type() !== "error") return;
        const path = new URL(entry.location().url || page.url()).pathname;
        // The local test accounts share an IP and register() honours Retry-After.
        if (
          ["/api/auth/sign-up/email", "/api/auth/get-session"].includes(path) &&
          entry
            .text()
            .startsWith(
              "Failed to load resource: the server responded with a status of 429 ",
            )
        )
          return;
        errors.push(`${entry.text()} ${path}`);
      });
      await page.goto("/");
      await expect(
        page.getByRole("button", { name: "Crea un account" }),
      ).toBeVisible();
      await scan(page, "Accesso");
      await register(
        page,
        "Lea",
        `accessibility-${crypto.randomUUID()}@example.test`,
      );
      await scan(page, "Home");
      const navigation = page.getByRole("button", {
        name: "Apri menu di navigazione",
        exact: true,
      });
      if (await navigation.isVisible()) await navigation.click();
      await openAccountMenu(page);
      await page
        .getByRole("button", { name: "Il mio profilo", exact: true })
        .click();
      const profile = page.getByRole("dialog", { name: "Lea", exact: true });
      const phone = profile.getByLabel("Telefono (facoltativo)");
      await expect(profile.getByLabel("Paese e prefisso")).toHaveValue("IT");
      await phone.fill("abc");
      await expect(phone).toHaveAttribute("aria-invalid", "true");
      await expect(phone).toHaveValue("");
      await scan(page, "Profilo e telefono non valido");
      await profile
        .getByRole("button", { name: "Chiudi", exact: true })
        .click();
      await expect(profile).toBeHidden();
      const closeAccount = page.getByRole("button", {
        name: "Chiudi menu account",
        exact: true,
      });
      if (await closeAccount.isVisible()) await closeAccount.click();
      const mobileNavigation = page.getByRole("dialog", {
        name: "Menu di navigazione",
      });
      if (await mobileNavigation.isVisible()) {
        await mobileNavigation
          .getByRole("button", { name: "Chiudi navigazione", exact: true })
          .click();
        await expect(mobileNavigation).toBeHidden();
      }
      const agenda = page.getByRole("region", { name: "Agenda personale" });
      await agenda
        .getByRole("button", { name: "Nuovo promemoria", exact: true })
        .click();
      await expect(agenda.getByLabel("Cosa ricordare")).toBeVisible();
      await scan(page, "Promemoria dalla Home");
      await page
        .getByRole("region", { name: "Personale", exact: true })
        .getByRole("button", { name: "Documenti", exact: true })
        .click();
      await expect(
        page
          .getByRole("region", { name: "Documenti personali", exact: true })
          .getByRole("button", { name: "Nuova nota", exact: true }),
      ).toBeVisible();
      await scan(page, "Documenti personali");
      const utilities = page.getByRole("navigation", {
        name: "Utility personali",
      });
      await utilities
        .getByRole("button", { name: "Tu ed Emme", exact: true })
        .click();
      await expect(
        page.getByRole("textbox", { name: "Messaggio", exact: true }),
      ).toBeVisible();
      await scan(page, "Tu ed Emme");
      await page
        .getByRole("button", { name: "Torna a tutti gli spazi", exact: true })
        .click();
      await fillWorkspaceName(page, "Revisione accessibilità");
      await scan(page, "Creazione spazio");
      await page
        .getByRole("button", { name: "Crea spazio", exact: true })
        .click();
      await expect(
        page.getByRole("heading", {
          name: "Revisione accessibilità",
          exact: true,
        }),
      ).toBeVisible();
      const editor = page.getByRole("textbox", {
        name: "Messaggio",
        exact: true,
      });
      await editor.focus();
      await editor.fill("Rivediamo il documento insieme.");
      await expect(
        editor,
        "La bozza è presente prima di aprire gli strumenti",
      ).toHaveValue("Rivediamo il documento insieme.");
      await scan(page, "Chat con bozza");
      for (const [panel, title, ready] of [
        ["artifacts", "Condivisi", "Nuova nota"],
        ["people", "Persone e accesso", "Invita una persona"],
        ["context", "Contesto condiviso", "Consulta riferimenti e proposte"],
        ["work", "In programma", "Nuova attività"],
      ] as const) {
        await openWorkspacePanel(page, panel, { dock: false });
        const dialog = page.getByRole("dialog", { name: title, exact: true });
        await expect(dialog.getByText(ready, { exact: true })).toBeVisible();
        await expect(
          dialog.getByRole("button", { name: "Riprova", exact: true }),
        ).toHaveCount(0);
        await expect(
          dialog.getByRole("status").filter({ hasText: /Caricamento/i }),
        ).toHaveCount(0);
        await scan(page, panel);
        for (const key of ["Tab", "Shift+Tab"]) {
          await page.keyboard.press(key);
          await expect
            .poll(() =>
              dialog.evaluate((node) => node.contains(document.activeElement)),
            )
            .toBe(true);
        }
        await dialog.getByRole("button", { name: "Chiudi pannello" }).focus();
        await page.keyboard.press("Enter");
        await expect(dialog).toBeHidden();
        const drawer = page.getByRole("dialog", {
          name: "Menu di navigazione",
        });
        if (await drawer.isVisible()) {
          await page.keyboard.press("Escape");
          await expect(drawer).toBeHidden();
        }
        await expect(editor).toHaveValue("Rivediamo il documento insieme.");
      }
      expect(
        errors,
        "Console e JavaScript durante il percorso ordinario",
      ).toEqual([]);
    } finally {
      await context.close();
    }
  });
}
