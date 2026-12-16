import { test, expect } from "@playwright/test";
import axe from "axe-core";
import { openWithSession, fillWorkspaceName, register } from "./helpers";

test("Home prioritises recent conversations and keeps personal tools reachable at every viewport", async ({
  page,
}, info) => {
  await register(page, "Gioia", `home-${crypto.randomUUID()}@example.test`);
  const accept = page.getByRole("button", {
    name: "Accetto la regola d’uso della beta",
  });
  await accept.click();
  await expect(accept).toHaveCount(0);
  await fillWorkspaceName(page, "Interviste ai tester");
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  await expect(
    page.getByRole("heading", { name: "Interviste ai tester", exact: true }),
  ).toBeVisible();
  await openWithSession(page, "/");
  const room = "Lancio RIMIAM";
  await fillWorkspaceName(page, room);
  await expect(
    page.getByRole("region", { name: "Agenda personale" }),
  ).toHaveCount(0);
  await expect(
    page.getByRole("region", { name: "Personale", exact: true }),
  ).toHaveCount(0);
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  await expect(
    page.getByRole("heading", { name: room, exact: true }),
  ).toBeVisible();
  const workspace = new URL(page.url()).searchParams.get("workspace")!;
  const preview = "Il prototipo è pronto per il prossimo incontro.";
  const response = await page.request.post(
    `/api/v1/workspaces/${workspace}/commands`,
    {
      headers: { Origin: new URL(page.url()).origin },
      data: {
        commandId: crypto.randomUUID(),
        command: { type: "message.send", content: preview },
      },
    },
  );
  expect(response.ok()).toBe(true);
  const editor = page.locator(".conversation-composer").getByRole("textbox", {
    name: "Messaggio",
    exact: true,
  });
  const draft = "Nota solo mia, ancora da inviare.";
  await editor.fill(draft);
  await expect
    .poll(() =>
      page.evaluate(
        (text) =>
          Object.keys(sessionStorage).some(
            (key) =>
              key.endsWith(":message") &&
              JSON.parse(sessionStorage.getItem(key)!).text === text,
          ),
        draft,
      ),
    )
    .toBe(true);
  await openWithSession(page, "/");
  const directory = page.getByRole("region", {
    name: "Elenco degli spazi disponibili",
  });
  const personal = page.getByRole("region", { name: "Personale", exact: true });
  const today = page.getByRole("region", { name: "Agenda personale" });
  await expect(directory.getByText(preview)).toBeVisible();
  await expect(directory.getByText("Bozza", { exact: true })).toBeVisible();
  await expect(directory).not.toContainText(draft);
  await expect(
    today.getByText("Nessun impegno per questa giornata."),
  ).toBeVisible();
  await today.getByRole("button", { name: "Nuovo appuntamento" }).click();
  await today
    .getByLabel("Titolo", { exact: true })
    .fill("Rivedere il prototipo");
  await today.getByRole("button", { name: "Salva appuntamento" }).click();
  await expect(today.getByText("Rivedere il prototipo")).toBeVisible();
  for (const [width, height] of [
    [320, 640],
    [390, 844],
    [768, 1024],
    [1440, 900],
  ]) {
    await page.setViewportSize({ width, height });
    await expect
      .poll(async () => {
        return page.locator("main").evaluate((main) => {
          const sections = [
            "Elenco degli spazi disponibili",
            "Personale",
            "Agenda personale",
          ].map((label) =>
            main
              .querySelector(`section[aria-label="${label}"]`)!
              .getBoundingClientRect(),
          );
          return sections.every(
            (box, index) =>
              index === 0 || sections[index - 1].bottom <= box.top + 1,
          );
        });
      })
      .toBe(true);
    await expect(directory.getByText(room, { exact: true })).toBeInViewport();
    for (const label of ["Tu ed Emme", "Documenti", "Promemoria"]) {
      const shortcut = personal.getByRole("button", {
        name: label,
        exact: true,
      });
      await expect(shortcut).toBeVisible();
      expect(
        Math.round((await shortcut.boundingBox())!.height),
      ).toBeGreaterThanOrEqual(44);
    }
    expect(
      await page.evaluate(() => document.documentElement.scrollWidth),
    ).toBeLessThanOrEqual(width);
    if (width === 390 || width === 1440) {
      const colors = new Set<string>();
      await page.mouse.move(1, 1);
      for (const colorScheme of ["light", "dark"] as const) {
        await page.emulateMedia({ colorScheme });
        colors.add(
          await page
            .locator("body")
            .evaluate((body) => getComputedStyle(body).backgroundColor),
        );
        const path = info.outputPath(
          `home-${width}${colorScheme === "dark" ? "-dark" : ""}.png`,
        );
        await page.screenshot({ path, animations: "disabled" });
        await info.attach(`Home ${width} × ${height} · ${colorScheme}`, {
          path,
          contentType: "image/png",
        });
      }
      expect(colors.size).toBe(2);
    }
  }
  await today.getByRole("button", { name: "Nuovo promemoria" }).click();
  await expect(today.getByLabel("Cosa ricordare")).toBeVisible();
  await today.getByRole("button", { name: "Annulla" }).click();
  await directory.getByRole("button", { name: new RegExp(room) }).click();
  await expect(
    page.getByRole("heading", { name: room, exact: true }),
  ).toBeVisible();
  await expect(editor).toHaveValue(draft);
  await editor.fill("");
  await expect
    .poll(() =>
      page.evaluate(() =>
        Object.keys(sessionStorage).some((key) => key.endsWith(":message")),
      ),
    )
    .toBe(false);
  await openWithSession(page, "/");
  await expect(directory.getByText(preview)).toBeVisible();
  await expect(directory.getByText("Bozza", { exact: true })).toHaveCount(0);
  await directory.getByRole("button", { name: new RegExp(room) }).click();
  await editor.click();
  const chooser = page.getByLabel("Scegli file e foto");
  await expect(chooser).toBeEnabled();
  await chooser.setInputFiles({
    name: "allegato-personale.txt",
    mimeType: "text/plain",
    buffer: Buffer.from("Non inviato"),
  });
  await expect(
    page.getByRole("list", { name: "Allegati in ordine di invio" }),
  ).toContainText("allegato-personale.txt");
  // The attachment metadata is dropped only after its IndexedDB write.
  await expect
    .poll(() =>
      page.evaluate(() =>
        Object.keys(sessionStorage).some((key) =>
          key.startsWith("rimiam:file-order:"),
        ),
      ),
    )
    .toBe(false);
  await openWithSession(page, "/");
  await expect(directory.getByText("Bozza", { exact: true })).toBeVisible();
  await expect(directory).not.toContainText("allegato-personale.txt");
});

test("Home filters unread chats and mentions across activity days", async ({
  page,
}, info) => {
  await register(
    page,
    "Gioia",
    `home-filters-${crypto.randomUUID()}@example.test`,
  );
  await page
    .getByRole("button", { name: "Accetto la regola d’uso della beta" })
    .click();
  await page.getByRole("button", { name: "Salta", exact: true }).click();
  const dates = await page.evaluate(() =>
    [
      [0, 10, 42],
      [0, 10, 18],
      [0, 9, 56],
      [1, 18, 7],
      [1, 16, 32],
    ].map(([days, hours, minutes]) => {
      const date = new Date();
      date.setDate(date.getDate() - days);
      date.setHours(hours, minutes, 0, 0);
      return date.toISOString();
    }),
  );
  const common = {
    mentionCount: 0,
    requestCount: 0,
    firstMentionId: null,
    firstRequestId: null,
  };
  // Isolate dates, counters and mixed entry types independently of the host clock and account history.
  const spaces: import("../../src/contracts/conversation-reading").ConversationDirectoryEntry[] =
    [
      {
        ...common,
        id: crypto.randomUUID(),
        name: "Lancio RIMIAM",
        lastActivityAt: dates[0],
        preview: "Ho aggiornato il titolo della copertina.",
        unreadCount: 3,
        mentionCount: 2,
        firstMentionId: crypto.randomUUID(),
      },
      {
        ...common,
        id: crypto.randomUUID(),
        name: "Officina stampa",
        lastActivityAt: dates[2],
        preview: "Prove di stampa.pdf",
        unreadCount: 0,
      },
      {
        ...common,
        id: crypto.randomUUID(),
        name: "Beta RIMIAM",
        lastActivityAt: dates[4],
        preview: "Sul telefono la lista si legge meglio.",
        unreadCount: 2,
      },
    ];
  const direct: import("../../src/contracts/direct-chat").DirectEntry[] = [
    {
      id: crypto.randomUUID(),
      contactId: crypto.randomUUID(),
      name: "Nicolò",
      photoVersion: null,
      lastActivityAt: dates[1],
      preview: "Ci sentiamo alle tre?",
      unreadCount: 1,
    },
    {
      id: crypto.randomUUID(),
      contactId: crypto.randomUUID(),
      name: "Giulia",
      photoVersion: null,
      lastActivityAt: dates[3],
      preview: "Perfetto, ci aggiorniamo domani.",
      unreadCount: 0,
    },
  ];
  await page.route("**/api/workspaces", (route) =>
    route.fulfill({ json: spaces }),
  );
  await page.route("**/api/v1/direct-chats", (route) =>
    route.fulfill({ json: direct }),
  );
  const { user, session } = await (
    await page.request.get("/api/auth/get-session")
  ).json();
  await page.evaluate(
    ({ actor, session, first, second, workspace, pending }) => {
      const saved = JSON.stringify({
        text: "Contenuto riservato",
        scope: pending + ":all:",
      });
      localStorage.setItem("rimiam:direct-draft:" + actor + ":" + first, saved);
      localStorage.setItem(
        "rimiam:direct-draft:another-actor:" + second,
        saved,
      );
      sessionStorage.setItem(
        "rimiam-draft:another-session:" + workspace + ":message",
        saved,
      );
      const key = "rimiam-draft:" + session + ":" + pending;
      sessionStorage.setItem(key + ":message", saved);
      sessionStorage.setItem(key + ":submitted", saved);
      sessionStorage.setItem(key + ":receipt", crypto.randomUUID());
    },
    {
      actor: user.id,
      session: session.id,
      first: direct[0].id,
      second: direct[1].id,
      workspace: spaces[0].id,
      pending: spaces[1].id,
    },
  );
  await openWithSession(page, "/");
  const directory = page.getByRole("region", {
    name: "Elenco degli spazi disponibili",
  });
  const names = directory.getByRole("listitem").locator("strong");
  await expect(names).toHaveText([
    "Lancio RIMIAM",
    "Nicolò",
    "Officina stampa",
    "Giulia",
    "Beta RIMIAM",
  ]);
  await expect(
    directory.getByRole("list", { name: "Oggi" }).getByRole("listitem"),
  ).toHaveCount(3);
  await expect(
    directory.getByRole("list", { name: "Ieri" }).getByRole("listitem"),
  ).toHaveCount(2);
  await expect(directory.getByText("Bozza", { exact: true })).toHaveCount(1);
  await expect(
    directory.getByRole("button", { name: /Nicolò.*Bozza/ }),
  ).toBeVisible();
  await expect(directory).not.toContainText("Contenuto riservato");
  const unread = directory.getByRole("button", {
    name: "Da leggere",
    exact: true,
  });
  await expect(unread).toHaveAccessibleDescription("Conversazioni · 3");
  await expect(
    directory.getByRole("button", { name: "Menzioni", exact: true }),
  ).toHaveAccessibleDescription("Conversazioni · 1");
  await unread.click();
  await expect(unread).toHaveAttribute("aria-pressed", "true");
  await expect(names).toHaveText(["Lancio RIMIAM", "Nicolò", "Beta RIMIAM"]);
  const search = directory.getByRole("button", {
    name: "Cerca persone e spazi",
  });
  const field = directory.getByRole("searchbox");
  await search.click();
  await expect(field).toBeFocused();
  await field.fill("  NiCoLo  ");
  await expect(names).toHaveText(["Nicolò"]);
  await field.fill("riservato");
  await expect(
    directory.getByText("Nessuna conversazione trovata."),
  ).toBeVisible();
  await field.fill("officina");
  await expect(names).toHaveCount(0);
  await field.fill("rimiam");
  await expect(unread).toHaveAccessibleDescription("Conversazioni · 2");
  await expect(names).toHaveText(["Lancio RIMIAM", "Beta RIMIAM"]);
  await directory
    .getByRole("button", { name: "Menzioni", exact: true })
    .click();
  await expect(names).toHaveText(["Lancio RIMIAM"]);
  await field.press("Escape");
  await expect(search).toBeFocused();
  await expect(names).toHaveText(["Lancio RIMIAM"]);
  await expect(
    directory.getByRole("button", {
      name: "Apri la prima menzione in Lancio RIMIAM",
    }),
  ).toBeVisible();
  await directory.getByRole("button", { name: "Tutte", exact: true }).click();
  const rail = page.getByRole("navigation", {
    name: "I tuoi spazi",
    exact: true,
  });
  const railNames = rail.locator(".rail-space-name");
  const original = spaces.map((space) => space.name);
  const pin = rail
    .getByRole("button", { name: "Fissa spazio", exact: true })
    .last();
  await expect(railNames).toHaveText(original);
  // A device may deny storage access. Pinning must never hide a room.
  await page.evaluate(() => {
    const write = Storage.prototype.setItem;
    Storage.prototype.setItem = function (key, value) {
      if (key.startsWith("rimiam:rail-pins:")) {
        Storage.prototype.setItem = write;
        throw new DOMException("Quota", "QuotaExceededError");
      }
      write.call(this, key, value);
    };
  });
  await pin.focus();
  await pin.press("Enter");
  await expect(rail.getByRole("status")).toContainText("Impossibile salvare");
  await expect(railNames).toHaveText(original);
  await pin.focus();
  await expect(pin).toHaveAccessibleDescription("Beta RIMIAM");
  await pin.press("Enter");
  await expect(railNames).toHaveText([
    "Beta RIMIAM",
    "Lancio RIMIAM",
    "Officina stampa",
  ]);
  await expect(names.first()).toHaveText("Lancio RIMIAM");
  await openWithSession(page, "/");
  await expect(railNames.first()).toHaveText("Beta RIMIAM");
  await expect(names.first()).toHaveText("Lancio RIMIAM");
  const unpin = rail.getByRole("button", {
    name: "Rimuovi dai fissati",
    exact: true,
  });
  await expect(unpin).toHaveAccessibleDescription("Beta RIMIAM");
  await unpin.click();
  await expect(railNames).toHaveText(original);
  // Neither stale ids nor another account's preference may alter the directory.
  await page.evaluate(
    ({ actor, id }) => {
      localStorage.setItem("rimiam:rail-pins:other", JSON.stringify([id]));
      localStorage.setItem(
        "rimiam:rail-pins:" + actor,
        JSON.stringify([crypto.randomUUID()]),
      );
      window.dispatchEvent(new Event("storage"));
    },
    { actor: user.id, id: spaces[2].id },
  );
  await expect(railNames).toHaveText(original);
  for (const [width, height, scheme] of [
    [320, 640, "light"],
    [390, 844, "dark"],
    [768, 1024, "light"],
    [1440, 900, "light"],
  ] as const) {
    await page.setViewportSize({ width, height });
    await page.emulateMedia({ colorScheme: scheme });
    await search.click();
    await expect(field).toBeVisible();
    await expect
      .poll(() => page.evaluate(() => document.documentElement.scrollWidth))
      .toBeLessThanOrEqual(width);
    const close = directory.getByRole("button", { name: "Chiudi la ricerca" });
    expect((await close.boundingBox())!.width).toBeGreaterThanOrEqual(44);
    if (width === 390 || width === 1440) {
      if (!(await page.evaluate(() => "axe" in window)))
        await page.addScriptTag({ content: axe.source });
      const failures = await directory.evaluate(async (element) => {
        const { violations } = await window.axe.run(element, {
          runOnly: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"],
          resultTypes: ["violations"],
        });
        return violations.flatMap(({ id, nodes }) =>
          nodes.map(({ failureSummary, target }) => ({
            id,
            failureSummary,
            target,
          })),
        );
      });
      expect(failures).toEqual([]);
      await info.attach(`Ricerca · ${width} · ${scheme}`, {
        body: await directory.screenshot({ animations: "disabled" }),
        contentType: "image/png",
      });
    }
    await close.click();
    const layout = await directory.evaluate((root) => {
      const row = root.querySelector("li")!,
        button = row.querySelector("button")!,
        mention = row.querySelector(
          "button[aria-label^='Apri la prima menzione']",
        )!;
      const spiralWidth = button
        .querySelector("svg")!
        .getBoundingClientRect().width;
      const name = button.querySelector("strong")!.getBoundingClientRect(),
        time = row.querySelector("time")!.getBoundingClientRect(),
        badge = mention.getBoundingClientRect();
      return {
        overflow: document.documentElement.scrollWidth > window.innerWidth,
        readableGlyph: spiralWidth >= 22,
        separated: name.right <= badge.left && badge.right <= time.left,
        mentionReachable: mention.contains(
          document.elementFromPoint(
            badge.left + badge.width / 2,
            badge.top + badge.height / 2,
          ),
        ),
      };
    });
    expect(layout).toEqual({
      overflow: false,
      readableGlyph: true,
      separated: true,
      mentionReachable: true,
    });
    if (width === 320 || width === 390 || width === 1440) {
      await page.mouse.move(0, 0);
      await page.evaluate(() =>
        window.scrollTo({ top: 0, behavior: "instant" }),
      );
      const path = info.outputPath(`conversazioni-${width}-${scheme}.png`);
      await page.screenshot({ path, animations: "disabled", fullPage: true });
      await info.attach(`Conversazioni · ${width} · ${scheme}`, {
        path,
        contentType: "image/png",
      });
    }
  }
});
