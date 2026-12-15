import { expect, test } from "@playwright/test";
import { register, fillWorkspaceName, openMessageComposer } from "./helpers";

test("search stays in the current chat, preserves the draft and opens the original", async ({
  page,
}, info) => {
  test.setTimeout(150000);
  const errors: string[] = [];
  page.on("pageerror", (error) => errors.push(error.message));
  await register(page, "Alice", crypto.randomUUID() + "@example.test");
  await fillWorkspaceName(page, "Quaderno di squadra");
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  const input = await openMessageComposer(page);
  const text = "Riunione di lunedì per il bilancio";
  await input.fill(text);
  await page
    .locator(".conversation-composer")
    .getByRole("button", { name: "Invia", exact: true })
    .click();
  const message = page.locator("[data-chat-message]").filter({ hasText: text });
  await expect(message).toBeVisible();
  await input.fill("Da finire");
  const trigger = page.getByRole("button", {
    name: "Cerca nella chat",
    exact: true,
  });
  for (const [width, height] of [
    [320, 568],
    [390, 844],
    [844, 390],
    [768, 1024],
    [1440, 900],
  ]) {
    await page.setViewportSize({ width, height });
    await expect(trigger).toBeInViewport();
    const header = page.locator(".workspace-header");
    await expect
      .poll(() => header.evaluate((el) => el.scrollWidth - el.clientWidth))
      .toBeLessThanOrEqual(1);
    await trigger.click();
    const dialog = page.getByRole("dialog", { name: "Cerca nella chat" });
    const q = dialog.getByRole("searchbox");
    await expect(q).toBeFocused();
    await q.fill("Da finire");
    await expect(dialog.getByText("Nessun messaggio trovato.")).toBeVisible();
    await q.fill("alice");
    await expect(dialog.getByText(text)).toBeVisible();
    await q.fill("LUNEDI");
    await expect(dialog.getByText(text)).toBeVisible();
    await expect
      .poll(() => dialog.evaluate((el) => el.scrollWidth - el.clientWidth))
      .toBeLessThanOrEqual(1);
    if (process.env.RIMIAM_CAPTURE)
      await page.screenshot({
        path: info.outputPath("search-" + width + ".png"),
      });
    if (width === 1440) {
      await dialog.getByText(text).click();
      await expect(message).toBeFocused();
    } else {
      await q.press("Escape");
      await expect(trigger).toBeFocused();
    }
    await expect(input).toHaveValue("Da finire");
  }
  expect(errors).toEqual([]);
});
