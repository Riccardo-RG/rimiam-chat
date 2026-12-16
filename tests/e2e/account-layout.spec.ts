import { expect, test, type Locator } from "@playwright/test";
import {
  fillWorkspaceName,
  openAccountAppearance,
  openAccountMenu,
  openWithSession,
  register,
} from "./helpers";

test.use({ hasTouch: true });

test("profile, appearance, assistant and notification controls fit each viewport", async ({
  page,
}, info) => {
  test.setTimeout(150000);
  const errors: string[] = [];
  page.on("pageerror", (error) => errors.push(error.message));
  const name = "Riccardo Grandinetti";
  await register(
    page,
    name,
    `riccardo+${crypto.randomUUID().slice(0, 6)}@example.test`,
  );
  await page
    .getByRole("button", { name: "Accetto la regola d’uso della beta" })
    .click();
  await page.getByRole("button", { name: "Salta", exact: true }).click();
  await fillWorkspaceName(page, "Lancio RIMIAM");
  await page
    .getByLabel("Modello o agente dello spazio")
    .selectOption("test-agent");
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  const bell = page.getByRole("button", { name: "Notifiche di questo spazio" });
  await expect(bell).toBeVisible();
  const workspaceURL = page.url();

  for (const [width, height] of [
    [1440, 900],
    [390, 844],
    [320, 568],
  ]) {
    await page.setViewportSize({ width, height });
    async function check(area: Locator, id: string) {
      await expect(area).toBeVisible();
      for (const select of await area.locator("select:visible").all())
        expect((await select.boundingBox())!.height).toBeGreaterThanOrEqual(44);
      expect(
        await area.evaluate((el) => el.scrollWidth - el.clientWidth),
      ).toBeLessThanOrEqual(1);
      if (process.env.RIMIAM_CAPTURE) {
        await page.mouse.move(1, 1);
        for (const colorScheme of ["light", "dark"] as const) {
          await page.emulateMedia({ colorScheme });
          await page.screenshot({
            path: info.outputPath(
              `riflesso2-web-${id}-${width}-${colorScheme}.png`,
            ),
            animations: "disabled",
          });
        }
      }
    }
    await openWithSession(page, workspaceURL);
    await bell.tap();
    const notifications = page.getByRole("region", {
      name: "Preferenze delle notifiche",
    });
    await expect(
      notifications.getByText("Verifica delle notifiche…"),
    ).toHaveCount(0);
    await check(notifications, "notifiche");
    await notifications
      .getByText("Come ricevere gli avvisi sul telefono", { exact: true })
      .tap();
    await expect(
      notifications.getByText("Android.", { exact: true }),
    ).toBeVisible();
    await check(notifications, "avvisi");

    await openWithSession(page, "/");
    await page
      .getByRole("region", { name: "Personale", exact: true })
      .getByRole("button", { name: "Configura Emme" })
      .tap();
    const settings = page.getByRole("dialog", { name: "Configura Emme" });
    await expect(settings.getByLabel("Nome dell’assistente")).toHaveValue(
      "Emme",
    );
    await check(settings, "emme");
    await settings.getByRole("button", { name: "Chiudi", exact: true }).tap();
    if (width < 761)
      await page
        .getByRole("button", { name: "Apri menu di navigazione" })
        .tap();
    await openAccountMenu(page);
    const menu = page.locator(".account-options");
    await check(menu, "account");
    const profileButton = menu.getByRole("button", {
      name: `${name} Il mio profilo`,
      exact: true,
    });
    await profileButton.tap();
    const profile = page.getByRole("dialog", { name, exact: true });
    await expect(profile.getByLabel("Paese e prefisso")).toHaveValue("IT");
    await check(profile, "profilo");
    const phone = profile.getByLabel("Telefono (facoltativo)");
    await phone.fill("123abc");
    await expect(phone).toHaveValue("");
    await expect(phone).toHaveAttribute("aria-invalid", "true");
    await phone.fill("0600000001");
    await expect(
      profile.getByRole("button", { name: "Salva numero" }),
    ).toBeEnabled();
    await phone.fill("");
    await expect(phone).toHaveAttribute("aria-invalid", "false");
    await profile.getByRole("button", { name: "Chiudi", exact: true }).tap();
    await expect(profileButton).toBeFocused();
    await openAccountAppearance(page);
    await expect(menu.getByLabel("Colore di accento")).toBeInViewport({
      ratio: 1,
    });
    await expect(
      page
        .locator(".rail-body")
        .getByRole("button", { name: "I tuoi spazi", exact: true }),
    ).toBeInViewport({ ratio: 1 });
    await expect(page.locator(".rail-account-name")).toBeInViewport({
      ratio: 1,
    });
    await check(menu, "aspetto");
  }
  expect(errors).toEqual([]);
});
