import { expect, test, type Page } from "@playwright/test";
import {
  fillWorkspaceName,
  openMessageComposer,
  openWorkspacePanel,
  register,
  reloadWithSession,
} from "./helpers";

async function skipGuide(page: Page) {
  await page
    .getByRole("button", { name: "Accetto la regola d’uso della beta" })
    .click();
  await page.getByRole("button", { name: "Salta", exact: true }).click();
}

test("two new members skip the guide, exchange a photo, return to its message and withdraw it for both", async ({
  page: owner,
  browser,
}) => {
  test.setTimeout(180000);
  const guest = await browser.newPage({
    viewport: { width: 390, height: 844 },
    hasTouch: true,
  });
  const tag = crypto.randomUUID(),
    space = "Foto " + tag.slice(0, 8),
    guestEmail = "foto-" + tag + "@example.test";
  const caption = "La copertina blu",
    reply = "Ho visto la copertina.";
  try {
    await register(owner, "Alba", "autore-" + tag + "@example.test");
    await skipGuide(owner);
    await register(guest, "Leo", guestEmail);
    await skipGuide(guest);
    await fillWorkspaceName(owner, space);
    await owner
      .getByRole("textbox", { name: /Invita persone/ })
      .fill(guestEmail);
    await owner.getByLabel(/Confermo che chi accetta/).check();
    await owner
      .getByRole("button", { name: "Crea spazio e invita", exact: true })
      .click();
    await expect(
      owner.getByRole("heading", { name: space, exact: true }),
    ).toBeVisible();
    await guest.bringToFront();
    await guest.evaluate(() => window.dispatchEvent(new Event("focus")));
    const inbox = guest.getByRole("region", { name: "Inviti ricevuti" });
    await expect(inbox).toContainText(space);
    if (!(await inbox.getByRole("checkbox").isVisible()))
      await inbox.getByText("Vedi invito", { exact: true }).click();
    await inbox.getByLabel(/Accetto esplicitamente di entrare/).check();
    await inbox
      .getByRole("button", { name: "Accetta invito ed entra" })
      .click();
    await expect(
      guest.getByRole("heading", { name: space, exact: true }),
    ).toBeVisible();
    await (await openMessageComposer(owner)).fill(caption);
    const [chooser] = await Promise.all([
      owner.waitForEvent("filechooser"),
      owner
        .getByRole("button", { name: "Allega un file o una foto", exact: true })
        .click(),
    ]);
    await chooser.setFiles({
      name: "copertina.png",
      mimeType: "image/png",
      buffer: Buffer.from(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNgaPgPAAIDAYAkYfWXAAAAAElFTkSuQmCC",
        "base64",
      ),
    });
    await owner.getByRole("button", { name: "Invia", exact: true }).click();
    const guestOriginal = guest
      .locator("article[data-chat-message]")
      .filter({ hasText: caption })
      .first();
    await expect(guestOriginal).toBeVisible();
    const id = await guestOriginal.getAttribute("id");
    await guestOriginal.getByLabel(/Opzioni del messaggio/).click();
    await expect(
      guestOriginal.locator(".message-details [popover]"),
    ).toBeInViewport({ ratio: 1 });
    await expect(
      guestOriginal.getByRole("button", { name: "Elimina per tutti" }),
    ).toHaveCount(0);
    await guestOriginal
      .getByRole("button", { name: "Rispondi", exact: true })
      .click();
    await (await openMessageComposer(guest)).fill(reply);
    await guest.getByRole("button", { name: "Invia", exact: true }).click();
    await expect(owner.locator(".messages")).toContainText(reply);
    await reloadWithSession(guest);
    await openWorkspacePanel(guest, "artifacts", { dock: false });
    const shared = guest.getByRole("dialog", {
      name: /^(Condivisi|Documenti)$/,
    });
    await shared.getByRole("button", { name: "Media", exact: true }).click();
    await shared
      .getByRole("button", { name: "Apri copertina.png", exact: true })
      .click();
    const preview = guest.getByRole("dialog", { name: "copertina.png" });
    await expect(preview.getByRole("img")).toBeVisible();
    const url = await preview
      .getByRole("link", { name: "Scarica originale" })
      .getAttribute("href");
    await preview.getByRole("button", { name: "Vai al messaggio" }).click();
    await expect(guest.locator("#" + id)).toBeFocused();
    const original = owner.locator("#" + id);
    await original.getByLabel(/Opzioni del messaggio/).click();
    const remove = original.getByRole("button", { name: "Elimina per tutti" });
    await expect(
      original.locator(".message-details [popover]").getByRole("button").last(),
    ).toHaveAccessibleName("Elimina per tutti");
    await remove.click();
    const dialog = owner.getByRole("dialog", {
      name: "Eliminare questo messaggio?",
    });
    await expect(dialog).toContainText(space);
    await dialog.getByRole("button", { name: "Annulla" }).click();
    await expect(original).toContainText(caption);
    await remove.click();
    await dialog.getByRole("button", { name: "Elimina per tutti" }).click();
    for (const page of [owner, guest]) {
      await expect(page.locator("#" + id)).toContainText("Messaggio eliminato");
      await expect(
        page.locator("article[data-chat-message]").filter({ hasText: reply }),
      ).toContainText("Messaggio eliminato");
      await expect(page.locator(".messages")).not.toContainText(caption);
    }
    expect((await guest.request.get(url!)).status()).toBe(404);
    await reloadWithSession(guest);
    await expect(guest.locator("#" + id)).toContainText("Messaggio eliminato");
    await openWorkspacePanel(guest, "artifacts", { dock: false });
    await shared.getByRole("button", { name: "Media", exact: true }).click();
    await expect(
      shared.getByText("copertina.png", { exact: true }),
    ).toHaveCount(0);
  } finally {
    await guest.close();
  }
});
