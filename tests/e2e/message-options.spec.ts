import { expect, test, type Page } from "@playwright/test";
import {
  fillWorkspaceName,
  joinTestWorkspace,
  openWithSession,
  register,
} from "./helpers";

test.use({ hasTouch: process.env.RIMIAM_CAPTURE !== "desktop" });

test("message actions stay beside the selected row on narrow, wide and short screens", async ({
  page,
  browser,
  hasTouch,
}, info) => {
  test.setTimeout(120000);
  const errors: string[] = [];
  page.on("pageerror", (e) => errors.push(e.message));
  const peer = await browser.newPage();
  try {
    const name = "Lancio RIMIAM";
    await register(page, "Riccardo", crypto.randomUUID() + "@example.test");
    await fillWorkspaceName(page, name);
    await page
      .getByLabel("Modello o agente dello spazio")
      .selectOption("test-agent");
    await page
      .getByRole("button", { name: "Crea spazio", exact: true })
      .click();
    await expect(
      page.getByRole("heading", { name, exact: true }),
    ).toBeVisible();
    await joinTestWorkspace(page, peer, name, "Giulia");
    const workspace = new URL(page.url()).searchParams.get("workspace");
    async function send(from: Page, content: string, quoteMessageId?: string) {
      const response = await from.request.post(
        "/api/v1/workspaces/" + workspace + "/commands",
        {
          headers: { Origin: new URL(from.url()).origin },
          data: {
            commandId: crypto.randomUUID(),
            command: { type: "message.sendGroup", content, quoteMessageId },
          },
        },
      );
      expect(response.ok()).toBe(true);
      return (await response.json()).result.messageId as string;
    }
    const question = await send(
      peer,
      "Quando mostriamo la nuova chat al team?",
    );
    await send(peer, "Ho preparato anche la versione per telefono.");
    const answer = await send(
      page,
      "Direi venerdì mattina. Ti va bene alle dieci?",
      question,
    );
    await send(peer, "Perfetto, preparo gli inviti.");
    await openWithSession(page, "/?workspace=" + workspace);
    const row = page.locator("#source-" + answer);
    const options = row.getByLabel(/Opzioni del messaggio/);
    const panel = row.locator(".message-details [popover]");
    await expect(row.locator(".message-quote")).toContainText("Giulia");
    const beta = page.getByRole("button", {
      name: "Accetto la regola d’uso della beta",
    });
    if (await beta.isVisible()) {
      await beta.click();
      await expect(beta).toBeHidden();
    }
    const skip = page.getByRole("button", { name: "Salta", exact: true });
    if (await skip.isVisible()) await skip.click();
    const screen = async (label: string) => {
      if (process.env.RIMIAM_CAPTURE)
        await page.screenshot({
          path: info.outputPath(label + ".png"),
          animations: "disabled",
        });
    };
    const phone = [390, 844],
      desktop = [1440, 900];
    for (const [width, height] of [
      ...(hasTouch ? [phone, desktop] : [desktop, phone]),
      [320, 568],
      [667, 320],
    ]) {
      await page.setViewportSize({ width, height });
      await page.emulateMedia({
        colorScheme: width === 390 || width === 667 ? "dark" : "light",
        reducedMotion: width === 320 ? "reduce" : "no-preference",
      });
      await page.mouse.move(1, 1);
      await row.evaluate((node) => node.scrollIntoView({ block: "center" }));
      await expect(options).toBeVisible();
      await options.scrollIntoViewIfNeeded();
      await screen("chat-" + width);
      const oldHeight = await row.evaluate((node) => node.clientHeight);
      if (hasTouch) await options.tap();
      else await options.click();
      await expect(panel).toBeInViewport({ ratio: 1 });
      await expect(panel.getByRole("button").first()).toHaveAccessibleName(
        "Rispondi",
      );
      await expect(panel.getByRole("button").first()).not.toBeFocused();
      await expect(panel.getByRole("button").last()).toHaveAccessibleName(
        "Elimina per tutti",
      );
      expect(await row.evaluate((node) => node.clientHeight)).toBe(oldHeight);
      expect(
        await panel.evaluate((node) => node.scrollWidth <= node.clientWidth),
      ).toBe(true);
      if (await page.evaluate(() => matchMedia("(pointer: coarse)").matches))
        await expect
          .poll(() =>
            panel
              .getByRole("button")
              .evaluateAll((buttons) =>
                Math.min(
                  ...buttons.map((item) => item.getBoundingClientRect().height),
                ),
              ),
          )
          .toBeGreaterThanOrEqual(44);
      await screen("menu-" + width);
      if (width === 1440) {
        const bounds = await panel.boundingBox();
        const quote = await row.locator(".message-quote").boundingBox();
        expect(bounds!.y + bounds!.height).toBeLessThan(quote!.y);
        await row.locator(".message-body").hover();
        await page.mouse.wheel(0, 100);
        await expect(panel).toBeHidden();
        await options.click();
      }
      await panel.getByText("Richiedi una risposta", { exact: true }).click();
      await expect(
        panel.getByRole("checkbox", { name: "Giulia" }),
      ).toBeVisible();
      await panel.getByText("Richiedi una risposta", { exact: true }).click();
      await panel.getByText("Dettagli e origine", { exact: true }).click();
      await expect(panel.getByText(/Atto umano originale/)).toBeVisible();
      await panel.getByText("Dettagli e origine", { exact: true }).click();
      await page.keyboard.press("Escape");
      await expect(panel).toBeHidden();
      await expect(options).toBeFocused();
    }
    expect(errors).toEqual([]);
  } finally {
    await peer.close();
  }
});
