import { expect, test } from "@playwright/test";
import {
  composerDelivery,
  composerToolsButton,
  fillWorkspaceName,
  register,
} from "./helpers";

test.describe("touch navigation with enlarged text", () => {
  test.use({ hasTouch: true, viewport: { width: 375, height: 667 } });
  test("chat search and activity keep separate touch targets at 200% text", async ({
    page,
  }) => {
    await register(page, "Alice", crypto.randomUUID() + "@example.test");
    await fillWorkspaceName(page, "Pianificazione di un viaggio in gruppo");
    await page.getByRole("button", { name: "Crea spazio", exact: true }).tap();
    const tools = page.locator(".workspace-header-tools");
    const control = (name: string) =>
      tools.getByRole("button", { name, exact: true });
    const search = control("Cerca nella chat");
    const activity = control("Attività dello spazio");
    await expect(activity).toBeVisible();
    await page.evaluate(() =>
      document.documentElement.style.setProperty("font-size", "200%"),
    );
    for (const width of [375, 320, 430, 390]) {
      await page.setViewportSize({ width, height: 667 });
      const targets = [
        "Chat",
        "Condivisi",
        "Cerca nella chat",
        "Attività dello spazio",
        "Notifiche di questo spazio",
      ];
      const bounds: { right: number; top: number; bottom: number }[] = [];
      for (const name of targets) {
        const { left, right, top, bottom, reachable } = await control(
          name,
        ).evaluate((el) => {
          const { left, right, top, bottom, height, width } =
            el.getBoundingClientRect();
          return {
            left,
            right,
            top,
            bottom,
            reachable:
              width >= 44 &&
              height >= 44 &&
              el.contains(
                document.elementFromPoint(left + width / 2, top + height / 2),
              ),
          };
        });
        expect(reachable, name + " at " + width + "px").toBe(true);
        for (const target of bounds) {
          if (target.bottom > top + 1 && bottom > target.top + 1)
            expect(left, name + " at " + width + "px").toBeGreaterThanOrEqual(
              target.right - 1,
            );
        }
        expect(right).toBeLessThanOrEqual(width);
        bounds.push({ right, top, bottom });
      }
    }
    await search.tap();
    await expect(
      page.getByRole("dialog", { name: "Cerca nella chat" }),
    ).toBeVisible();
    await page.keyboard.press("Escape");
    await activity.tap();
    await expect(
      page.getByRole("region", { name: "Attività dello spazio" }),
    ).toBeVisible();
  });
  test("landscape at 200% keeps the draft, tools and send alongside a readable chat", async ({
    page,
  }) => {
    await register(page, "Giulia", crypto.randomUUID() + "@example.test");
    await page
      .getByRole("button", { name: "Accetto la regola d’uso della beta" })
      .click();
    await page.getByRole("button", { name: "Salta", exact: true }).click();
    await fillWorkspaceName(page, "Lancio RIMIAM");
    await page.getByRole("button", { name: "Crea spazio", exact: true }).tap();
    const editor = page.getByRole("textbox", {
      name: "Messaggio",
      exact: true,
    });
    const history = page.locator(".messages");
    await editor.tap();
    await editor.fill("Ho aggiornato il piano di lavoro.");
    await composerDelivery(page).submit.tap();
    await expect(history).toContainText("Ho aggiornato il piano di lavoro.");
    await page.setViewportSize({ width: 844, height: 390 });
    await page.evaluate(() =>
      document.documentElement.style.setProperty("font-size", "200%"),
    );
    const draft =
      "Rivediamo la presentazione insieme?\nSegno qui le modifiche.";
    await editor.tap();
    await editor.fill(draft);
    await expect(history).toBeVisible();
    // At least one full line of the conversation must fit above the editor.
    await expect
      .poll(() =>
        history.evaluate(
          (el) =>
            el.clientHeight >=
            parseFloat(getComputedStyle(document.documentElement).fontSize) *
              1.5,
        ),
      )
      .toBe(true);
    const tools = composerToolsButton(page);
    await tools.tap();
    const actions = page
      .locator(".composer-tools")
      .getByRole("button", { name: "Azioni" });
    await expect(actions).toBeInViewport();
    await tools.tap();
    await expect(editor).toHaveValue(draft);
    await composerDelivery(page).submit.tap();
    await expect(editor).toHaveValue("");
    await expect(
      history.getByText("Rivediamo la presentazione insieme?"),
    ).toHaveCount(1);
  });
});
