import { expect, test, type Locator, type Page } from "@playwright/test";
import { pool } from "../../src/server/db";
import { personalChatAct } from "../../src/server/personal-chats";
import { workspaceConsultation } from "../../src/server/private-consultation";
import type { StructuredModel } from "../../src/server/structured-llm";
import {
  joinTestWorkspace,
  navigateWithSession,
  openWorkspacePanel,
  openWithSession,
  register,
  reloadWithSession,
} from "./helpers";

function requireTestDatabase() {
  const local = new URL(process.env.DATABASE_URL!);
  if (
    process.env.MIRIAM_E2E !== "true" ||
    !["localhost", "127.0.0.1"].includes(local.hostname) ||
    !/^\/miriam_e2e(?:_\d+)?$/.test(local.pathname)
  )
    throw new Error("Isolated local test database required");
}

async function addNote(diary: Locator, body: string) {
  await diary.getByRole("button", { name: "Aggiungi nota" }).click();
  const input = diary.getByRole("textbox", { name: "Testo della nota" });
  await input.fill(body);
  await expect(diary.getByRole("button", { name: "Salva nota" })).toHaveCSS(
    "background-image",
    /linear-gradient\(112deg,/,
  );
  if (await diary.evaluate(() => matchMedia("(pointer: coarse)").matches)) {
    const editor = await input.boundingBox();
    expect(editor).not.toBeNull();
    for (const label of ["Salva nota", "Annulla"]) {
      const button = await diary
        .getByRole("button", { name: label })
        .boundingBox();
      expect(button).not.toBeNull();
      expect(button!.y + button!.height).toBeLessThanOrEqual(editor!.y);
    }
  }
  await diary.getByRole("button", { name: "Salva nota" }).click();
  await expect(diary.locator("li").filter({ hasText: body })).toHaveCount(1);
}

async function applyWebUpdate(page: Page, whileBlocked?: () => Promise<void>) {
  const { release } = await (await page.request.get("/api/release")).json();
  let next = true;
  const match = "**/api/release";
  await page.route(match, (route) =>
    route.fulfill({ json: { release: next ? "diary-update" : release } }),
  );
  await page.evaluate(() => window.dispatchEvent(new Event("pageshow")));
  const update = page.getByRole("dialog", { name: "Aggiornamento necessario" });
  await expect(update).toBeVisible();
  await whileBlocked?.();
  next = false;
  await navigateWithSession(page, () =>
    Promise.all([
      page.waitForEvent("domcontentloaded"),
      update.getByRole("button", { name: "Aggiorna ora" }).click(),
    ]),
  );
  await page.unroute(match);
}

test("the Home journal shortcut opens on the first click even if the Home reads fail", async ({
  page,
}) => {
  await register(page, "Ada", crypto.randomUUID() + "@example.test");
  const release = Promise.withResolvers<void>();
  const beta = Promise.withResolvers<void>();
  const directory = Promise.withResolvers<void>();
  await page.route("**/api/workspaces", async (route) => {
    directory.resolve();
    await release.promise;
    await route.fulfill({
      status: 503,
      json: { error: "SERVICE_UNAVAILABLE" },
    });
  });
  await page.route("**/api/v1/beta-rules", async (route) => {
    beta.resolve();
    await release.promise;
    await route.fulfill({
      status: 503,
      json: { error: "SERVICE_UNAVAILABLE" },
    });
  });
  await reloadWithSession(page);
  const shortcut = page
    .getByRole("region", { name: "Personale", exact: true })
    .getByRole("button", { name: "Diario", exact: true });
  try {
    await Promise.all([directory.promise, beta.promise]);
    await expect(shortcut).toBeDisabled();
  } finally {
    release.resolve();
  }
  await shortcut.click();
  const diary = page.getByRole("region", {
    name: "Diario personale",
    exact: true,
  });
  await expect(diary).toHaveCount(1);
  await expect(
    diary.getByRole("button", { name: "Aggiungi nota" }),
  ).toBeVisible();
});

for (const personal of [false, true]) {
  test(`a required Web update preserves an unsaved ${personal ? "personal" : "space"} journal note`, async ({
    page,
  }) => {
    await register(page, "Ada", crypto.randomUUID() + "@example.test");
    if (personal) {
      await page
        .getByRole("region", { name: "Personale", exact: true })
        .getByRole("button", { name: "Diario", exact: true })
        .click();
    } else {
      const create = await page.request.post("/api/v1/workspaces", {
        headers: { Origin: new URL(page.url()).origin },
        data: { name: "Appunti di gruppo", commandId: crypto.randomUUID() },
      });
      expect(create.ok()).toBe(true);
      const { id } = await create.json();
      await openWithSession(page, "/?workspace=" + id + "&panel=diary");
    }
    const diary = page.getByRole("region", {
      name: personal ? "Diario personale" : "Diario dello spazio",
    });
    await expect(diary).toHaveCount(1);
    const note = diary.getByRole("textbox", { name: "Testo della nota" });
    const body = "Rivedere il preventivo domani.";
    await diary.getByRole("button", { name: "Aggiungi nota" }).click();
    await note.fill(body);
    await applyWebUpdate(page);
    // The session may be rate-limited during reload. Measure restoration
    // from the time the journal is available to this account again.
    await expect(diary).toBeVisible();
    await expect(note).toHaveValue(body, { timeout: 5000 });
    await expect(
      diary.getByRole("button", { name: "Aggiungi nota" }),
    ).toHaveCount(0);
    await expect(diary.getByRole("listitem")).toHaveCount(0);
    await diary
      .getByRole("button", { name: personal ? "Annulla" : "Salva nota" })
      .click();
    await expect(note).toHaveCount(0);
    await expect(
      diary.getByRole("button", { name: "Aggiungi nota" }),
    ).toBeFocused();
    await reloadWithSession(page);
    await expect(
      diary.getByRole("button", { name: "Aggiungi nota" }),
    ).toBeVisible();
    await expect(note).toHaveCount(0);
    await expect(
      diary.getByRole("listitem").filter({ hasText: body }),
    ).toHaveCount(personal ? 0 : 1);
  });
}

test("the English journal fits a narrow screen, keeps long notes readable and navigates older notes by keyboard", async ({
  page,
}) => {
  await register(page, "Vera", crypto.randomUUID() + "@example.test");
  const origin = new URL(page.url()).origin;
  const profile = await page.request.get("/api/v1/profile");
  await expect(profile).toBeOK();
  const actor = (await profile.json()).id;
  const headers = { Origin: origin };
  const creation = await page.request.post("/api/v1/workspaces", {
    headers,
    data: { name: "Quaderno prove", commandId: crypto.randomUUID() },
  });
  expect(creation.ok()).toBe(true);
  const { id } = await creation.json();
  const changedAccount = await page.request.post(
    "/api/v1/workspaces/" + id + "/diary",
    {
      headers,
      data: {
        action: "create",
        expectedActorId: crypto.randomUUID(),
        id: crypto.randomUUID(),
        body: "Bozza aperta da un altro account.",
      },
    },
  );
  expect(changedAccount.status()).toBe(409);
  expect((await changedAccount.json()).error.code).toBe("AUTH_CONTEXT_CHANGED");
  for (let i = 0; i < 31; i++) {
    const saved = await page.request.post(
      "/api/v1/workspaces/" + id + "/diary",
      {
        headers,
        data: {
          action: "create",
          expectedActorId: actor,
          id: crypto.randomUUID(),
          body:
            i === 30 ? "Appunti " + "a".repeat(1650) : "Nota originale " + i,
        },
      },
    );
    expect(saved.ok()).toBe(true);
  }
  await page
    .context()
    .addCookies([{ name: "rimiam-ui-language", value: "en", url: origin }]);
  await page.setViewportSize({ width: 320, height: 740 });
  await openWithSession(page, "/?workspace=" + id + "&panel=diary");
  const diary = page.getByRole("region", { name: "Space journal" });
  await expect(diary.getByRole("listitem")).toHaveCount(30);
  const add = diary.getByRole("button", { name: "Add note" });
  await add.click();
  await expect(diary.getByRole("textbox", { name: "Note text" })).toBeFocused();
  await expect(diary.getByRole("button", { name: "Save note" })).toBeDisabled();
  await diary.getByRole("button", { name: "Cancel" }).click();
  await expect(add).toBeFocused();
  expect(
    await diary.evaluate((node) => node.scrollWidth <= node.clientWidth),
  ).toBe(true);
  const older = diary.getByRole("button", { name: "Older notes" });
  await older.focus();
  await older.press("Enter");
  await expect(diary.getByRole("listitem")).toHaveCount(1);
  await expect(diary).toBeFocused();
  await expect(
    diary.getByText("Nota originale 0", { exact: true }),
  ).toBeVisible();
  await diary.getByRole("button", { name: "Add to context" }).press("Enter");
  await expect(
    diary.getByRole("button", { name: "Remove from context" }),
  ).toBeFocused();
  requireTestDatabase();
  await pool.query(
    "UPDATE membership SET contributes=false WHERE workspace_id=$1 AND user_id=$2",
    [id, actor],
  );
  const newer = diary.getByRole("button", { name: "Newer notes" });
  await newer.focus();
  await newer.press("Enter");
  await expect(diary.getByRole("listitem")).toHaveCount(30);
  await expect(
    diary.getByText("Nota originale 0", { exact: true }),
  ).toHaveCount(0);
  await expect(diary.getByRole("switch")).toBeDisabled();
  await expect(diary.getByText("Outside context", { exact: true })).toHaveCount(
    30,
  );
  await expect(
    diary.getByRole("button", { name: "Add to context" }),
  ).toHaveCount(0);
  await older.press("Enter");
  await expect(diary.getByText("In context", { exact: true })).toBeVisible();
  await expect(
    diary.getByRole("button", { name: "Remove from context" }),
  ).toHaveCount(0);
});

test("a contributor can write and connect the space journal; personal notes stay in the owner's archive across conversations", async ({
  page,
  browser,
}) => {
  test.setTimeout(160_000);
  const errs: string[] = [];
  page.on("pageerror", (err) => errs.push(err.message));
  await register(page, "Anna", crypto.randomUUID() + "@example.test");
  const group = "Prove del diario";
  const result = await page.request.post("/api/v1/workspaces", {
    headers: { Origin: new URL(page.url()).origin },
    data: { name: group, commandId: crypto.randomUUID() },
  });
  expect(result.ok()).toBe(true);
  const { id } = await result.json();
  await openWithSession(page, "/?workspace=" + id);
  const guestContext = await browser.newContext({
    hasTouch: true,
    locale: "it-IT",
    viewport: { width: 390, height: 844 },
    baseURL: new URL(page.url()).origin,
  });
  try {
    const guest = await guestContext.newPage();
    guest.on("pageerror", (err) => errs.push(err.message));
    await joinTestWorkspace(page, guest, group, "Luca");
    await openWorkspacePanel(page, "diary");
    const space = page.getByRole("region", { name: "Diario dello spazio" });
    await expect(space.getByRole("switch")).not.toBeChecked();
    const shared = "Appunti della prova di novembre";
    await addNote(space, shared);
    const row = space.getByRole("listitem").filter({ hasText: shared });
    await expect(row).toContainText("Anna");
    await expect(row.locator("time")).toHaveAttribute("datetime", /T/);

    await openWorkspacePanel(guest, "diary", { dock: false });
    const guestDiary = guest.getByRole("region", {
      name: "Diario dello spazio",
    });
    await expect(guestDiary.getByText(shared)).toBeVisible();
    const guestNote = guestDiary
      .getByRole("listitem")
      .filter({ hasText: shared });
    await guestNote.getByRole("button", { name: "Aggiungi al contesto" }).tap();
    await expect(
      guestNote.getByRole("button", { name: "Rimuovi dal contesto" }),
    ).toBeVisible();
    await expect(guestDiary.getByRole("switch")).not.toBeChecked();
    await guestDiary.getByRole("switch").click();
    await expect(guestDiary.getByRole("status")).toHaveText(
      "Diario collegato.",
    );
    await addNote(guestDiary, "Il secondo test è previsto venerdì.");
    await expect(
      guestDiary.getByText("Inclusa con tutto il diario"),
    ).toHaveCount(2);
    await expect(
      guestDiary.getByRole("button", { name: /al contesto|dal contesto/ }),
    ).toHaveCount(0);
    expect(
      await guestDiary.evaluate((node) => node.scrollWidth <= node.clientWidth),
    ).toBe(true);

    // Change the state twice more to distinguish a stale command from a lost acknowledgement.
    await guestDiary.getByRole("switch").click();
    await expect(guestDiary.getByRole("status")).toHaveText(
      "Selezione per nota attiva.",
    );
    await expect(
      guestNote.getByRole("button", { name: "Rimuovi dal contesto" }),
    ).toBeVisible();
    await expect(
      guestDiary.getByRole("button", { name: "Aggiungi al contesto" }),
    ).toHaveCount(1);
    await guestDiary.getByRole("switch").click();
    await expect(guestDiary.getByRole("status")).toHaveText(
      "Diario collegato.",
    );
    await space.getByRole("switch").click();
    await expect(space.getByRole("alert")).toContainText(
      "Controlla lo stato aggiornato",
    );
    await expect(space.getByRole("switch")).toBeChecked();
    await expect(
      space.getByText("Il secondo test è previsto venerdì."),
    ).toBeVisible();
    await space.getByRole("switch").click();
    await expect(space.getByRole("status")).toHaveText(
      "Selezione per nota attiva.",
    );
    await row.getByRole("button", { name: "Rimuovi dal contesto" }).click();
    await expect(
      row.getByRole("button", { name: "Aggiungi al contesto" }),
    ).toBeVisible();

    await openWithSession(page, "/");
    const home = page.getByRole("region", { name: "Personale", exact: true });
    await home.getByRole("button", { name: "Diario", exact: true }).click();
    const personal = page.getByRole("region", { name: "Diario personale" });
    await expect(personal.getByText("Nessuna nota nel diario.")).toBeVisible();
    const secret = "Rivedere gli appunti personali prima della riunione.";
    let dropReceipt = true;
    const diaryPath = "**/api/v1/workspaces/*/diary";
    await page.route(diaryPath, async (route) => {
      if (
        dropReceipt &&
        route.request().method() === "POST" &&
        route.request().postDataJSON().action === "create"
      ) {
        dropReceipt = false;
        const written = await route.fetch();
        expect(written.ok()).toBe(true);
        await route.abort("failed");
      } else await route.continue();
    });
    await personal.getByRole("button", { name: "Aggiungi nota" }).click();
    const field = personal.getByRole("textbox", { name: "Testo della nota" });
    await field.fill(secret);
    await personal.getByRole("button", { name: "Salva nota" }).click();
    await expect(personal.getByRole("alert")).toBeVisible();
    await expect(field).toHaveValue(secret);
    await applyWebUpdate(page);
    await expect(field).toHaveValue(secret);
    await personal.getByRole("button", { name: "Salva nota" }).click();
    await expect(field).toHaveCount(0);
    await expect(
      personal.getByRole("listitem").filter({ hasText: secret }),
    ).toHaveCount(1);
    await expect(
      personal.getByRole("button", { name: "Aggiungi nota" }),
    ).toBeFocused();
    await page.unroute(diaryPath);
    await personal
      .getByRole("button", { name: "Aggiungi al contesto" })
      .click();
    await expect(
      personal.getByRole("button", { name: "Rimuovi dal contesto" }),
    ).toBeVisible();
    const archive = new URL(page.url()).searchParams.get("workspace")!;
    const utilities = page.getByRole("navigation", {
      name: "Utility personali",
    });
    await utilities.getByRole("button", { name: "Tu ed Emme" }).click();
    await page.getByRole("button", { name: "Nuova conversazione" }).click();
    await expect
      .poll(() => new URL(page.url()).searchParams.get("workspace"))
      .not.toBe(archive);
    await utilities.getByRole("button", { name: "Diario" }).click();
    await expect(personal.getByText(secret)).toBeVisible();
    await expect(
      personal.getByRole("button", { name: "Rimuovi dal contesto" }),
    ).toBeVisible();
    await expect(personal.getByText(shared)).toHaveCount(0);
    expect(
      (
        await guest.request.get("/api/v1/workspaces/" + archive + "/diary")
      ).status(),
    ).toBe(403);
    // Simulate another open tab replacing the session, without a remount of this draft.
    await personal.getByRole("button", { name: "Aggiungi nota" }).click();
    const previousDraft = "Bozza di Anna ancora aperta.";
    await field.fill(previousDraft);
    const ownerCookies = await page.context().cookies();
    await page.context().addCookies(await guestContext.cookies());
    const rejected = page.waitForResponse(
      (r) => r.request().method() === "POST" && r.url().endsWith("/diary"),
    );
    await personal.getByRole("button", { name: "Salva nota" }).click();
    expect((await rejected).status()).toBe(409);
    await expect(
      page.getByRole("heading", { name: "I tuoi spazi", exact: true }),
    ).toBeVisible();
    await expect(page.getByText(group, { exact: true }).last()).toBeVisible();
    await expect(personal).toHaveCount(0);
    await page
      .getByRole("region", { name: "Personale", exact: true })
      .getByRole("button", { name: "Diario", exact: true })
      .click();
    await expect(personal.getByText("Nessuna nota nel diario.")).toBeVisible();
    await expect(personal.getByText(secret)).toHaveCount(0);
    await expect(field).toHaveCount(0);
    await personal.getByRole("button", { name: "Aggiungi nota" }).click();
    await expect(field).toHaveValue("");
    await openWithSession(guest, page.url());
    await guest.setViewportSize({ width: 390, height: 430 });
    const smallPersonal = guest.getByRole("region", {
      name: "Diario personale",
    });
    await addNote(smallPersonal, "Nota personale dal telefono.");
    await guest.reload();
    await expect(
      smallPersonal.getByText("Nota personale dal telefono."),
    ).toBeVisible();
    await guest.setViewportSize({ width: 320, height: 740 });
    await guest.addStyleTag({
      content: "html { font-size: 200% !important; }",
    });
    await smallPersonal.getByRole("button", { name: "Aggiungi nota" }).tap();
    await smallPersonal.getByRole("textbox").fill("Nota a testo ingrandito");
    const widths = await smallPersonal.locator("form").evaluate((form) => {
      const label = form.querySelector("label")!;
      const words = document.createRange();
      words.selectNodeContents(label);
      const texts = [...words.getClientRects()];
      const buttons = [...form.querySelectorAll("button")].map((b) =>
        b.getBoundingClientRect(),
      );
      const bounds = form.getBoundingClientRect();
      return {
        fits: [...texts, ...buttons].every(
          (r) => r.left >= bounds.left - 1 && r.right <= bounds.right + 1,
        ),
        clear: !texts.some((a) =>
          buttons.some(
            (b) =>
              a.right > b.left &&
              a.left < b.right &&
              a.top < b.bottom &&
              a.bottom > b.top,
          ),
        ),
        labelWidth: label.clientWidth,
        labelLines: texts.length,
        viewport: window.innerWidth,
      };
    });
    expect(widths).toMatchObject({ fits: true, clear: true, viewport: 320 });
    await test.info().attach("Diario touch · 320 px · testo 200%", {
      body: await guest.screenshot(),
      contentType: "image/png",
    });
    expect(widths.labelLines).toBeLessThanOrEqual(2);
    await expect(smallPersonal.getByRole("textbox")).toBeFocused();
    await smallPersonal.getByRole("button", { name: "Annulla" }).tap();
    await expect(
      smallPersonal.getByRole("button", { name: "Aggiungi nota" }),
    ).toBeFocused();
    // Both accounts may write in this group. A change of session during an
    // update must still discard the previous person's unpublished note.
    await openWithSession(guest, "/?workspace=" + id + "&panel=diary");
    const add = guestDiary.getByRole("button", { name: "Aggiungi nota" });
    await add.click();
    await guestDiary.getByRole("textbox").fill("Appunto di Luca in sospeso.");
    await applyWebUpdate(guest, () => guestContext.addCookies(ownerCookies));
    await expect(add).toBeVisible();
    await expect(guestDiary.getByRole("textbox")).toHaveCount(0);
    await add.click();
    await expect(guestDiary.getByRole("textbox")).toHaveValue("");
    expect(errs).toEqual([]);
  } finally {
    await guestContext.close();
  }
});

test("a cited journal note opens with its author, date and intact text from both group Context and personal consultation of that group", async ({
  page,
}) => {
  test.setTimeout(120_000);
  requireTestDatabase();
  const email = crypto.randomUUID() + "@example.test";
  await register(page, "Giulia", email);
  const {
    rows: [account],
  } = await pool.query(
    'SELECT u.id,s.id AS session FROM "user" u JOIN session s ON s."userId"=u.id WHERE u.email=$1 ORDER BY s."createdAt" DESC LIMIT 1',
    [email],
  );
  const headers = { Origin: new URL(page.url()).origin };
  const workspace = await page.request.post("/api/v1/workspaces", {
    headers,
    data: { name: "Ricerca sensori", commandId: crypto.randomUUID() },
  });
  expect(workspace.ok()).toBe(true);
  const { id: group } = await workspace.json();
  const url = "/api/v1/workspaces/" + group + "/diary";
  const body =
    "La calibrazione del sensore avverrà martedì.\nLa responsabile è Giulia.";
  const entry = crypto.randomUUID();
  expect(
    (
      await page.request.post(url, {
        headers,
        data: {
          action: "create",
          expectedActorId: account.id,
          id: entry,
          body,
        },
      })
    ).ok(),
  ).toBe(true);
  expect(
    (
      await page.request.post(url, {
        headers,
        data: {
          action: "link_entry",
          id: entry,
          expectedActorId: account.id,
          linked: true,
          expectedVersion: 0,
        },
      })
    ).ok(),
  ).toBe(true);
  const fixture: StructuredModel = {
    async generateJSON({ schema, prompt }) {
      const evidence = JSON.parse(prompt).evidence as { key: string }[];
      const key = "diary_entry:" + entry + ":1";
      expect(evidence.map((e) => e.key)).toContain(key);
      return schema.parse({
        answer: "La calibrazione è prevista martedì.",
        keys: [key],
        moreTerms: [],
      });
    },
  };
  const question = "Quando avverrà la calibrazione del sensore?";
  const answer = await workspaceConsultation(
    account.id,
    account.session,
    group,
    {
      action: "ask",
      id: crypto.randomUUID(),
      expectedActorId: account.id,
      kind: "context",
      question,
    },
    fixture,
  );
  expect(answer.references).toHaveLength(1);
  const reference = answer.references[0];
  expect(reference).toMatchObject({
    id: entry,
    kind: "diary_entry",
    version: 1,
  });
  await openWithSession(page, "/?workspace=" + group);
  await openWorkspacePanel(page, "context");
  const context = page.getByRole("region", { name: "Consulta il contesto" });
  await context
    .getByRole("button", { name: /Riprendi l’ultima consultazione/ })
    .click();
  const expectSource = async (trigger: Locator) => {
    const read = page.waitForResponse(
      (r) =>
        new URL(r.url()).pathname === url &&
        new URL(r.url()).searchParams.get("entry") === entry,
    );
    await trigger.click();
    expect((await read).status()).toBe(200);
    const detail = page
      .locator("section")
      .filter({
        has: page.getByRole("heading", {
          name: "Nota del diario",
          exact: true,
        }),
      })
      .last();
    await expect(detail.locator("strong")).toHaveText("Giulia");
    await expect(detail.locator("time")).toHaveAttribute("datetime", /T/);
    await expect(detail.locator("p[dir=auto]")).toHaveText(body);
  };
  await expectSource(context.getByRole("button", { name: reference.label }));
  await openWithSession(page, "/");
  await page
    .getByRole("region", { name: "Personale", exact: true })
    .getByRole("button", { name: "Tu ed Emme" })
    .click();
  await expect(
    page.getByRole("button", { name: "Nuova conversazione" }),
  ).toBeVisible();
  const thread = new URL(page.url()).searchParams.get("workspace")!;
  const identity = { expectedActorId: account.id, thread, target: group };
  await personalChatAct(account.id, account.session, {
    action: "select",
    ...identity,
    expectedVersion: 0,
  });
  await personalChatAct(
    account.id,
    account.session,
    {
      action: "ask",
      ...identity,
      expectedVersion: 1,
      id: crypto.randomUUID(),
      question,
    },
    fixture,
  );
  await reloadWithSession(page);
  const chat = page.getByRole("log", { name: "Messaggi con Emme" });
  await expectSource(chat.getByRole("button", { name: reference.label }));
});
