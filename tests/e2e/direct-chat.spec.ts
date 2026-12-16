import { expect, test, type Page } from "@playwright/test";
import {
  openWithSession,
  fillWorkspaceName,
  register,
  joinTestWorkspace,
  reloadWithSession,
  typeNewDraft,
} from "./helpers";

async function openContactChat(owner: Page, guest: Page, name: string) {
  const suffix = crypto.randomUUID();
  await register(owner, "Riccardo", "direct-" + suffix + "@example.test");
  await fillWorkspaceName(owner, name);
  await owner.getByRole("button", { name: "Crea spazio", exact: true }).click();
  await expect(owner.getByRole("heading", { name, exact: true })).toBeVisible();
  await joinTestWorkspace(owner, guest, name, "Matteo");
  await openWithSession(owner, "/");
  await owner.getByRole("button", { name: "Scrivi a un contatto" }).click();
  await owner
    .getByRole("button", { name: "Scrivi a Matteo", exact: true })
    .click();
  await expect(
    owner.getByRole("heading", { name: "Matteo", exact: true }),
  ).toBeVisible();
}

test("coalesces overlapping foreground events without sending a private draft", async ({
  page,
  browser,
}) => {
  const guest = await browser.newPage();
  try {
    await openContactChat(page, guest, "Sincronizzazione in privato");
    const composer = page.getByLabel("Messaggio privato");
    await composer.fill("Resta una bozza");
    const path = new URL(page.url()).pathname.replace(
      "/chat/",
      "/api/v1/direct-chats/",
    );
    let reads = 0;
    page.on("request", (request) => {
      if (
        request.method() === "GET" &&
        new URL(request.url()).pathname === path
      )
        reads++;
    });
    const refreshed = page.waitForResponse(
      (response) =>
        new URL(response.url()).pathname === path &&
        response.request().method() === "GET" &&
        response.ok(),
    );
    await page.evaluate(() => {
      window.dispatchEvent(new Event("online"));
      window.dispatchEvent(new Event("focus"));
      document.dispatchEvent(new Event("visibilitychange"));
    });
    await refreshed;
    expect(reads).toBe(1);
    await expect(composer).toHaveValue("Resta una bozza");
  } finally {
    await guest.close();
  }
});

test("a private chat checks a lost receipt without posting again or clearing a newer draft", async ({
  page,
  browser,
}) => {
  const guest = await browser.newPage();
  try {
    await openContactChat(page, guest, "Conferma in privato");
    const composer = page.getByLabel("Messaggio privato");
    const path = new URL(page.url()).pathname.replace(
      "/chat/",
      "/api/v1/direct-chats/",
    );
    const posts: string[] = [];
    await page.route(`**${path}`, async (route) => {
      const request = route.request();
      if (request.method() !== "POST" || request.postDataJSON().type !== "send")
        return route.continue();
      posts.push(request.postDataJSON().id);
      expect((await route.fetch()).ok()).toBe(true);
      await route.abort("failed");
    });
    await typeNewDraft(composer, "Messaggio precedente");
    await page.getByRole("button", { name: "Invia", exact: true }).click();
    await expect(
      page.getByRole("status").filter({ hasText: "Invio da verificare." }),
    ).toBeVisible();
    await composer.fill("Bozza successiva");
    await page.setViewportSize({ width: 360, height: 640 });
    await reloadWithSession(page);
    await expect(composer).toHaveValue("Bozza successiva");
    await expect(composer).not.toBeFocused();
    const check = page.getByRole("button", { name: "Verifica esito" });
    await expect(check).toBeInViewport({ ratio: 0.9 });
    await check.click();
    await expect(check).toBeHidden();
    await expect(composer).toHaveValue("Bozza successiva");
    await expect(
      page.getByText("Messaggio precedente", { exact: true }),
    ).toHaveCount(1);
    expect(posts).toHaveLength(1);
  } finally {
    await guest.close();
  }
});

test("two existing contacts message privately, give separate consent, and create a clean group with their chosen materials", async ({
  page,
  browser,
}) => {
  test.setTimeout(120000);
  const guest = await browser.newPage();
  try {
    await openContactChat(
      page,
      guest,
      "Gruppo iniziale " + crypto.randomUUID(),
    );
    const directInput = page.getByLabel("Messaggio privato");
    await directInput.fill("/task");
    await expect(
      page.getByRole("status").filter({ hasText: "Invia scrive a Matteo." }),
    ).toBeVisible();
    const recapTrigger = page.getByRole("button", {
      name: "Apri il tuo riepilogo",
    });
    await recapTrigger.click();
    await expect(
      page.getByRole("button", { name: "Riassumi per me" }),
    ).toBeDisabled();
    await page.keyboard.press("Escape");
    await expect(recapTrigger).toBeFocused();
    await recapTrigger.press("Enter");
    await page.getByRole("button", { name: "Chiudi", exact: true }).click();
    await expect(recapTrigger).toBeFocused();
    await expect(directInput).toHaveValue("/task");
    await directInput.fill("Privato tra noi");
    await page.getByLabel("Messaggio privato").press("Enter");
    await expect(
      page.getByText("Privato tra noi", { exact: true }),
    ).toBeVisible();
    await page.getByRole("button", { name: "Cerca nella chat" }).click();
    const search = page.getByRole("searchbox", { name: "Testo o autore" });
    await search.fill("privato tra noi");
    await search.press("Enter");
    await expect(
      page
        .locator("[data-chat-message]")
        .filter({ hasText: "Privato tra noi" }),
    ).toBeFocused();
    await openWithSession(guest, "/");
    await guest.getByRole("button", { name: /Riccardo.*Chat privata/ }).click();
    await expect(
      guest.getByText("Privato tra noi", { exact: true }),
    ).toBeVisible();
    const previewPath = new URL(page.url()).pathname.replace(
      "/chat/",
      "/api/v1/direct-chats/",
    );
    const me = (await (await page.request.get(previewPath)).json()).me;
    expect(
      (
        await page.request.post(previewPath, {
          headers: { Origin: new URL(page.url()).origin },
          data: {
            type: "send",
            id: crypto.randomUUID(),
            expectedActorId: me,
            text: "Nota per la demo",
            attachments: [
              {
                filename: "nota-privata.txt",
                bytesBase64: Buffer.from(
                  "Nota privata con <b>testo semplice</b>",
                ).toString("base64"),
              },
            ],
          },
        })
      ).ok(),
    ).toBe(true);
    const openFile = guest.getByRole("button", {
      name: "Apri anteprima di nota-privata.txt",
    });
    await openFile.click();
    const preview = guest.getByRole("dialog", { name: "nota-privata.txt" });
    await expect(
      preview.getByText("Nota privata con <b>testo semplice</b>", {
        exact: true,
      }),
    ).toBeVisible();
    await expect(
      preview.getByRole("link", { name: "Scarica originale" }),
    ).toBeVisible();
    await preview.getByRole("button", { name: "Vai al messaggio" }).click();
    await expect(preview).not.toBeVisible();
    await page
      .getByRole("button", { name: "Riepilogo personale", exact: true })
      .click();
    await page
      .getByRole("button", { name: "Consenti il riepilogo di questa chat" })
      .click();
    await expect(
      page.getByRole("button", { name: "Riassumi per me" }),
    ).toBeDisabled();
    await guest
      .getByRole("button", { name: "Riepilogo personale", exact: true })
      .click();
    await guest
      .getByRole("button", { name: "Consenti il riepilogo di questa chat" })
      .click();
    await expect(
      page.getByRole("button", { name: "Riassumi per me" }),
    ).toBeEnabled();
    // Delay delivery of an initiated request, then withdraw this same person's
    // consent. The real API receives the stale request and must decline it.
    const directPath = new URL(page.url()).pathname.replace(
      "/chat/",
      "/api/v1/direct-chats/",
    );
    let arrived = () => {},
      release = () => {};
    const received = new Promise<void>((done) => {
        arrived = done;
      }),
      hold = new Promise<void>((done) => {
        release = done;
      });
    await page.route(
      (url) => url.pathname === directPath,
      async (route) => {
        if (
          route.request().method() === "POST" &&
          route.request().postDataJSON()?.type === "recap"
        ) {
          arrived();
          await hold;
        }
        await route.continue();
      },
    );
    try {
      await page.getByRole("button", { name: "Riassumi per me" }).click();
      await received;
      await page
        .getByRole("button", { name: "Ritira il tuo consenso" })
        .click();
      await expect(
        page.getByRole("button", {
          name: "Consenti il riepilogo di questa chat",
        }),
      ).toBeVisible();
      const stale = page.waitForResponse(
        (r) =>
          new URL(r.url()).pathname === directPath &&
          r.request().method() === "POST" &&
          r.request().postDataJSON()?.type === "recap",
      );
      release();
      expect((await stale).status()).toBe(403);
    } finally {
      release();
    }
    await page
      .getByRole("button", { name: "Crea uno spazio con Matteo" })
      .click();
    await expect(
      page.getByText("Matteo", { exact: true }).last(),
    ).toBeVisible();
    await fillWorkspaceName(page, "Gruppo dedicato");
    await page.getByLabel("Allega file al nuovo spazio").setInputFiles({
      name: "scelto.txt",
      mimeType: "text/plain",
      buffer: Buffer.from("File nuovo"),
    });
    await page.locator('input[name="historyDisclosure"]').check();
    await page
      .getByRole("button", { name: "Crea spazio e invita", exact: true })
      .click();
    await expect(
      page.getByRole("heading", { name: "Gruppo dedicato" }),
    ).toBeVisible();
    await expect(page.locator(".messages")).not.toContainText(
      "Privato tra noi",
    );
    await expect(page.locator(".messages")).toContainText("scelto.txt");
  } finally {
    await guest.close();
  }
});

test("deleting a direct message requires confirmation with the contact and updates both readers and their quotes", async ({
  page,
  browser,
}) => {
  test.setTimeout(120000);
  const guest = await browser.newPage();
  try {
    await openContactChat(
      page,
      guest,
      "Gruppo per la chat " + crypto.randomUUID(),
    );
    const body = "Orario iniziale della riunione";
    const reply = "Confermo di aver letto";
    const filename = "promemoria-privato.txt";
    await page.getByLabel("Scegli file e foto").setInputFiles({
      name: filename,
      mimeType: "text/plain",
      buffer: Buffer.from("Appunti per la riunione"),
    });
    await page.getByLabel("Messaggio privato").fill(body);
    await page.getByRole("button", { name: "Invia", exact: true }).click();
    const row = page
      .locator("article")
      .filter({ has: page.getByText(body, { exact: true }) });
    await expect(
      row.getByRole("button", { name: "Apri anteprima di " + filename }),
    ).toBeVisible();
    const id = await row.getAttribute("id");
    expect(id).toBeTruthy();
    await openWithSession(guest, page.url());
    const source = guest.locator("#" + id);
    await expect(source.getByText(body, { exact: true })).toBeVisible();
    await expect(source.locator("summary")).toHaveCount(0);
    await source.getByRole("button", { name: "Rispondi" }).click();
    await guest.getByLabel("Messaggio privato").fill(reply);
    await guest.getByRole("button", { name: "Invia", exact: true }).click();
    const replyOn = (reader: Page) =>
      reader
        .locator("article")
        .filter({ has: reader.getByText(reply, { exact: true }) });
    await expect(
      replyOn(page).getByRole("button", { name: "Riccardo · " + body }),
    ).toBeVisible();
    await source.getByRole("button", { name: "Rispondi" }).click();
    await guest.getByLabel("Messaggio privato").fill("Bozza da conservare");

    await page.setViewportSize({ width: 375, height: 667 });
    await row.getByLabel("Opzioni del messaggio").click();
    const remove = row.getByRole("button", { name: "Elimina per tutti" });
    await remove.click();
    const confirm = page.getByRole("dialog", {
      name: "Eliminare questo messaggio?",
    });
    await expect(confirm).toContainText("nella chat con Matteo");
    await expect(confirm).toContainText("Gli allegati condivisi");
    const dialogBox = await confirm.boundingBox();
    expect(dialogBox).not.toBeNull();
    expect(dialogBox!.x).toBeGreaterThanOrEqual(0);
    expect(dialogBox!.x + dialogBox!.width).toBeLessThanOrEqual(375);
    expect(dialogBox!.y + dialogBox!.height).toBeLessThanOrEqual(667);
    await expect(
      confirm.getByRole("button", { name: "Annulla" }),
    ).toBeFocused();
    await confirm.getByRole("button", { name: "Annulla" }).click();
    await expect(confirm).toHaveCount(0);
    await expect(remove).toBeFocused();
    await expect(source.getByText(body, { exact: true })).toBeVisible();
    await remove.click();
    await confirm.getByRole("button", { name: "Elimina per tutti" }).click();
    await expect(confirm).toHaveCount(0);
    await expect(page.locator("#" + id)).toBeFocused();

    async function checkDeleted(reader: Page) {
      const removed = reader.locator("#" + id);
      await expect(
        removed.getByText("Messaggio eliminato", { exact: true }),
      ).toBeVisible();
      await expect(removed.locator("summary")).toHaveCount(0);
      await expect(
        removed.getByRole("button", { name: "Rispondi" }),
      ).toHaveCount(0);
      await expect(reader.getByText(body, { exact: false })).toHaveCount(0);
      await expect(
        reader.getByRole("button", { name: "Apri anteprima di " + filename }),
      ).toHaveCount(0);
      await expect(
        replyOn(reader).getByRole("button", {
          name: "Riccardo · Messaggio eliminato",
        }),
      ).toBeVisible();
    }
    await Promise.all([checkDeleted(page), checkDeleted(guest)]);
    await expect(guest.getByLabel("Messaggio privato")).toHaveValue(
      "Bozza da conservare",
    );
    await expect(
      guest.locator("form").getByText(/In risposta a.*Messaggio eliminato/),
    ).toBeVisible();
    await Promise.all([reloadWithSession(page), reloadWithSession(guest)]);
    await Promise.all([checkDeleted(page), checkDeleted(guest)]);
    await guest.context().addCookies([
      {
        name: "rimiam-ui-language",
        value: "en",
        url: new URL(guest.url()).origin,
      },
    ]);
    await reloadWithSession(guest);
    await expect(
      source.getByText("Message deleted", { exact: true }),
    ).toBeVisible();
    await expect(
      replyOn(guest).getByRole("button", {
        name: "Riccardo · Message deleted",
      }),
    ).toBeVisible();
    await expect(guest.getByLabel("Private message")).toHaveValue(
      "Bozza da conservare",
    );
  } finally {
    await guest.close();
  }
});
