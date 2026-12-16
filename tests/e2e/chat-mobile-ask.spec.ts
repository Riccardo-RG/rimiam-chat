import { expect, test } from "@playwright/test";
import {
  composerDelivery,
  composerToolsButton,
  fillWorkspaceName,
  register,
  joinTestWorkspace,
} from "./helpers";

test.use({
  viewport: { width: 390, height: 844 },
  hasTouch: true,
  isMobile: true,
});

test("rotating with more tools open keeps the draft and allows one-tap send", async ({
  page,
}) => {
  await register(page, "Giulia", crypto.randomUUID() + "@example.test");
  await fillWorkspaceName(page, "Lancio RIMIAM");
  await page.getByRole("button", { name: "Crea spazio", exact: true }).tap();
  const form = page.locator(".conversation-composer");
  const editor = form.getByRole("textbox", { name: "Messaggio", exact: true });
  const { submit } = composerDelivery(page);
  const draft = "Testo preparato in verticale";
  await editor.tap();
  await editor.fill(draft);
  const tools = composerToolsButton(page);
  await tools.tap();
  await expect(tools).toHaveAttribute("aria-expanded", "true");
  await page.setViewportSize({ width: 844, height: 390 });
  await expect(tools).toBeHidden();
  await expect(editor).toHaveValue(draft);
  await expect(submit).toHaveAccessibleName("Invia");
  await expect(form.locator(".composer-more")).toHaveAttribute(
    "aria-expanded",
    "false",
    { timeout: 3000 },
  );
  await submit.tap();
  await expect(editor).toHaveValue("");
  await expect(
    page.locator(".messages").getByText(draft, { exact: true }),
  ).toHaveCount(1);
});

test("the first suggested question prepares a draft and waits for an explicit send", async ({
  page,
}) => {
  await register(page, "Giulia", crypto.randomUUID() + "@example.test");
  await fillWorkspaceName(page, "Lancio RIMIAM");
  await page
    .getByLabel("Modello o agente dello spazio")
    .selectOption("test-agent");
  await page.getByRole("button", { name: "Crea spazio", exact: true }).tap();
  const prompt = page.getByRole("button", { name: "Facciamo il punto" });
  const editor = page.locator(".conversation-composer textarea");
  const { submit, choose } = composerDelivery(page);
  await expect(prompt).toBeVisible();
  const sent: string[] = [];
  page.on("request", (request) => {
    if (request.method() !== "POST" || !request.url().endsWith("/commands"))
      return;
    const type = request.postDataJSON()?.command?.type;
    if (type === "message.send" || type === "message.sendGroup")
      sent.push(type);
  });
  await page.screenshot({
    path: test.info().outputPath("primo-messaggio.png"),
    animations: "disabled",
  });
  await editor.tap();
  await choose("Invia", "tap");
  await prompt.tap();
  await expect(editor).toHaveValue(
    "Aiutaci a fare il punto su ciò che abbiamo condiviso.",
  );
  await expect(editor).toBeFocused();
  await expect(submit).toHaveAccessibleName("Coinvolgi Emme");
  await expect(prompt).toBeDisabled();
  await expect(page.locator('.messages article[data-self="true"]')).toHaveCount(
    0,
  );
  expect(sent).toEqual([]);
});

test("touch composer distinguishes asking Emme from sending to the group at narrow and landscape sizes", async ({
  page,
  browser,
}) => {
  test.setTimeout(120000);
  const guest = await browser.newPage();
  try {
    await register(page, "Fabio", crypto.randomUUID() + "@example.test");
    const group = "Studio Grafite";
    await fillWorkspaceName(page, group);
    await page
      .getByLabel("Modello o agente dello spazio")
      .selectOption("test-agent");
    await expect(page.getByLabel("Nuovo spazio", { exact: true })).toHaveValue(
      group,
    );
    await page.getByRole("button", { name: "Crea spazio", exact: true }).tap();
    await expect(
      page.getByRole("heading", { name: group, exact: true }),
    ).toBeVisible();
    await joinTestWorkspace(page, guest, group, "Sara");
    const form = page.locator(".conversation-composer");
    const input = form.getByRole("textbox", { name: "Messaggio", exact: true });
    const { submit: send, toggle, option, choose } = composerDelivery(page);
    const commands: string[] = [];
    page.on("request", (request) => {
      if (request.method() === "POST" && request.url().endsWith("/commands")) {
        const command = request.postDataJSON()?.command;
        if (
          command?.type === "message.send" ||
          command?.type === "message.sendGroup"
        )
          commands.push(command.content);
      }
    });
    await expect(toggle).toBeHidden();
    await input.tap();
    await expect(form.locator('button[type="submit"]')).toHaveCount(1);
    await expect(send).toHaveAccessibleName("Invia");
    await toggle.tap();
    await expect(option("Invia")).toHaveAttribute("aria-checked", "true");
    await expect(option("Coinvolgi Emme")).toHaveAttribute(
      "aria-checked",
      "false",
    );
    await option("Coinvolgi Emme").tap();
    await expect(send).toHaveAccessibleName("Coinvolgi Emme");
    await expect(send).toBeDisabled();
    await input.fill("Qual è il prossimo passo?");
    await toggle.tap();
    await expect(option("Coinvolgi Emme")).toHaveAttribute(
      "aria-checked",
      "true",
    );
    await expect(option("Invia")).toHaveAttribute("aria-checked", "false");
    await option("Invia").tap();
    await expect(input).toHaveValue("Qual è il prossimo passo?");
    await expect(send).toHaveAccessibleName("Invia");
    // Tapping the submit half to dismiss the menu cannot post the draft.
    await toggle.tap();
    await expect(input).toBeFocused();
    await send.tap();
    await expect(toggle).toHaveAttribute("aria-expanded", "false");
    await expect(input).toHaveValue("Qual è il prossimo passo?");
    expect(commands).toEqual([]);
    const requested = "@Emme Qual è il prossimo passo?";
    await toggle.dispatchEvent("pointerdown", {
      pointerType: "touch",
      isPrimary: true,
      button: 0,
    });
    await toggle.dispatchEvent("pointercancel", {
      pointerType: "touch",
      isPrimary: true,
      button: 0,
    });
    await input.dispatchEvent("keydown", {
      key: "Enter",
      code: "Enter",
      isComposing: true,
    });
    await expect(toggle).toHaveAttribute("aria-expanded", "false");
    expect(commands).toEqual([]);
    await choose("Coinvolgi Emme", "tap");
    const attach = form.getByRole("button", {
      name: "Allega un file o una foto",
      exact: true,
    });
    const tools = composerToolsButton(page);
    for (const [width, height] of [
      [390, 844],
      [320, 568],
      [844, 390],
    ]) {
      await page.setViewportSize({ width, height });
      if (width <= 390) {
        const title = page.getByRole("heading", { name: group, exact: true });
        await expect
          .poll(() =>
            title.evaluate((el) =>
              Math.max(
                el.scrollWidth - el.clientWidth,
                el.scrollHeight - el.clientHeight,
              ),
            ),
          )
          .toBeLessThanOrEqual(1);
      }
      if (width > height) {
        await input.evaluate((field) => {
          field.focus();
          const viewport = window.visualViewport!;
          Object.defineProperty(viewport, "height", {
            configurable: true,
            value: 145,
          });
          viewport.dispatchEvent(new Event("resize"));
        });
        await expect(page.locator("main.workspace")).toHaveAttribute(
          "data-short-composer",
          "",
        );
      }
      await expect(toggle).toBeInViewport({ ratio: 1 });
      await expect(send).toHaveAccessibleName("Coinvolgi Emme");
      await expect(send).toBeInViewport({ ratio: 1 });
      if (width <= 390) {
        await expect(tools).toHaveAttribute("aria-expanded", "false");
        const [clip, more, primary] = await Promise.all(
          [attach, tools, send].map((control) =>
            control.evaluate((el) => {
              const { top, left, right } = el.getBoundingClientRect();
              return { top, left, right };
            }),
          ),
        );
        expect(Math.abs(clip.top - primary.top)).toBeLessThan(3);
        expect(Math.abs(more.top - primary.top)).toBeLessThan(3);
        expect(clip.right).toBeLessThanOrEqual(more.left + 1);
        expect(more.right).toBeLessThanOrEqual(primary.left + 1);
        if (width === 320)
          await page.screenshot({
            path: test.info().outputPath("chat-emme-320.png"),
            animations: "disabled",
          });
      }
      const positions = await form.evaluate((element) => {
        const row = element
          .querySelector(".composer-row")!
          .getBoundingClientRect();
        const field = element
          .querySelector("textarea")!
          .getBoundingClientRect();
        const toggle = element
          .querySelector('.composer-delivery [aria-haspopup="menu"]')!
          .getBoundingClientRect();
        const send = element
          .querySelector("[data-primary-send]")!
          .getBoundingClientRect();
        return {
          line: field.width,
          available: row.width,
          afterField: Math.min(send.top, toggle.top) >= field.bottom - 1,
          together: Math.abs(toggle.top - send.top) < 6,
          fits:
            send.left >= row.left - 1 &&
            send.right <= toggle.left + 1 &&
            toggle.right <= row.right + 1,
          bottom: send.bottom,
        };
      });
      expect(positions.line).toBeGreaterThanOrEqual(positions.available - 2);
      expect(positions.afterField).toBe(true);
      expect(positions.together).toBe(true);
      expect(positions.fits).toBe(true);
      if (width > height) expect(positions.bottom).toBeLessThanOrEqual(145);
    }
    // Expanded tabs + native keyboard on iPhone Safari can leave 44px of Web content.
    await input.evaluate((field) => {
      field.focus();
      const viewport = window.visualViewport!;
      Object.defineProperty(viewport, "height", {
        configurable: true,
        value: 44,
      });
      viewport.dispatchEvent(new Event("resize"));
    });
    await expect
      .poll(() =>
        form.evaluate((element) => {
          const field = element
            .querySelector("textarea")!
            .getBoundingClientRect();
          const buttons = element.querySelectorAll(".composer-delivery button");
          return Array.from(buttons, (button) => {
            const rect = button.getBoundingClientRect();
            const point = document.elementFromPoint(
              rect.x + rect.width / 2,
              rect.y + rect.height / 2,
            );
            return {
              visible: rect.top >= -1 && rect.bottom <= 45,
              reachable: button.contains(point),
              separate: field.right <= rect.left + 1 && field.width >= 320,
            };
          });
        }),
      )
      .toEqual(
        Array(2).fill({ visible: true, reachable: true, separate: true }),
      );
    await toggle.tap();
    for (const name of ["Invia", "Coinvolgi Emme"]) {
      await expect
        .poll(() =>
          option(name).evaluate((item) => {
            const rect = item.getBoundingClientRect();
            return rect.top >= -1 && rect.bottom <= 45;
          }),
        )
        .toBe(true);
    }
    await option("Invia").tap();
    await expect(send).toHaveAccessibleName("Invia");
    await choose("Coinvolgi Emme", "tap");
    await expect(send).toHaveAccessibleName("Coinvolgi Emme");
    await expect(input).toHaveValue("Qual è il prossimo passo?");
    expect(commands).toEqual([]);
    await send.tap();
    await page.evaluate(() => {
      Reflect.deleteProperty(window.visualViewport!, "height");
      document
        .querySelector("main")
        ?.style.removeProperty("--chat-viewport-height");
      window.visualViewport!.dispatchEvent(new Event("resize"));
    });
    await expect(input).toHaveValue("");
    for (const user of [page, guest])
      await expect(
        user.locator(".messages").getByText(requested, { exact: true }),
      ).toHaveCount(1);
    await page.setViewportSize({ width: 320, height: 568 });
    await input.tap();
    await expect(send).toHaveAccessibleName("Invia");
    await toggle.tap();
    for (const name of ["Invia", "Coinvolgi Emme"])
      await expect(option(name)).toBeInViewport({ ratio: 1 });
    await page.screenshot({
      path: test.info().outputPath("chat-emme-menu-320.png"),
      animations: "disabled",
    });
    await input.tap({ position: { x: 8, y: 8 } });
    await expect(option("Invia")).toBeHidden();
    await input.fill("Questo è per il gruppo.");
    await send.tap();
    for (const user of [page, guest])
      await expect(
        user
          .locator(".messages")
          .getByText("Questo è per il gruppo.", { exact: true }),
      ).toHaveCount(1);
    expect(commands).toEqual([requested, "Questo è per il gruppo."]);
    await page.setViewportSize({ width: 390, height: 844 });
    await input.tap();
    await choose("Coinvolgi Emme", "tap");
    await input.fill("Puoi riepilogare le decisioni?");
    await expect(form.locator("#message-audience")).toContainText(
      "La domanda e la risposta di Emme saranno visibili al gruppo.",
    );
    await page.screenshot({
      path: test.info().outputPath("chat-emme-390.png"),
      animations: "disabled",
    });
    await choose("Invia", "tap");
    await input.fill("");
    for (const original of [
      "Emme è disponibile oggi?",
      "Ciao Emme, ci vediamo al parco.",
    ]) {
      await input.tap();
      await input.fill(original);
      await expect(send).toHaveAccessibleName("Coinvolgi Emme");
      await choose("Invia", "tap");
      await expect(input).toHaveValue(original);
      await expect(form.locator("#message-audience")).toContainText(
        "Il messaggio va al gruppo senza chiamare Emme.",
      );
      const delivery = page.waitForResponse(
        (response) =>
          response.request().method() === "POST" &&
          response.url().endsWith("/commands") &&
          response.request().postDataJSON().command?.type ===
            "message.sendGroup",
      );
      await send.tap();
      const response = await delivery;
      expect(response.ok()).toBe(true);
      expect(response.request().postDataJSON().command.content).toBe(original);
      await expect(input).toHaveValue("");
      for (const user of [page, guest])
        await expect(
          user.locator(".messages").getByText(original, { exact: true }),
        ).toHaveCount(1);
    }
    const workspaceId = new URL(page.url()).searchParams.get("workspace")!;
    const settings = await (
      await page.request.get(
        "/api/v1/assistant-settings?workspaceId=" + workspaceId,
      )
    ).json();
    const session = await (
      await page.request.get("/api/auth/get-session")
    ).json();
    const renamed = await page.request.post("/api/v1/assistant-settings", {
      headers: { Origin: new URL(page.url()).origin },
      data: {
        workspaceId,
        expectedActorId: session.user.id,
        expectedRevision: settings.revision,
        connectionId: settings.connectionId,
        connectionRevision: settings.connections.find(
          (c: { id: string }) => c.id === settings.connectionId,
        ).revision,
        displayName: "Luce",
        instructions: "",
      },
    });
    expect(renamed.ok()).toBe(true);
    await page.reload();
    await input.tap();
    await input.fill("Hai un suggerimento?");
    await choose("Coinvolgi Luce", "tap");
    await expect(send).toHaveAccessibleName("Coinvolgi Luce");
    await expect(form.locator("#message-audience")).toContainText(
      "La domanda e la risposta di Luce saranno visibili al gruppo.",
    );
    await send.tap();
    await expect(input).toHaveValue("");
    await expect(
      guest
        .locator(".messages")
        .getByText("@Emme Hai un suggerimento?", { exact: true }),
    ).toHaveCount(1);

    const alreadyAddressed = "@Luce, che ne pensi?";
    await input.tap();
    await input.fill(alreadyAddressed);
    await expect(send).toHaveAccessibleName("Coinvolgi Luce");
    await choose("Invia", "tap");
    await choose("Coinvolgi Luce", "tap");
    await choose("Coinvolgi Luce", "tap");
    await send.tap();
    await expect(input).toHaveValue("");
    await expect(
      guest.locator(".messages").getByText(alreadyAddressed, { exact: true }),
    ).toHaveCount(1);

    // Dismiss the keyboard outside the editor without opening space management.
    await page.locator("main > header").tap({ position: { x: 2, y: 2 } });
    await expect(toggle).toBeHidden();
  } finally {
    await guest.close();
  }
});

test("a space can chat without AI and its creator can connect the assistant without losing a draft", async ({
  page,
  browser,
}) => {
  test.setTimeout(120000);
  const guest = await browser.newPage();
  try {
    // In runs that enable the optional test model, simulate its disconnection.
    // Keep the real scope, permissions, catalog alternatives and saves.
    if (process.env.MIRIAM_E2E_CONSULTATION_MODEL === "true") {
      for (const participant of [page, guest])
        await participant.route(
          "**/api/v1/assistant-settings?workspaceId=*",
          async (route) => {
            const response = await route.fetch();
            const view = await response.json();
            for (const connection of view.connections)
              if (connection.id === "default") connection.configured = false;
            await route.fulfill({ response, json: view });
          },
        );
    }
    await register(page, "Ada", crypto.randomUUID() + "@example.test");
    const name = "Spazio senza AI " + crypto.randomUUID();
    await fillWorkspaceName(page, name);
    await page.getByRole("button", { name: "Crea spazio", exact: true }).tap();
    await expect(
      page.getByRole("heading", { name, exact: true }),
    ).toBeVisible();
    await joinTestWorkspace(page, guest, name, "Leo");
    await expect(page.locator(".conversation-empty")).toContainText(
      "Scrivi il primo messaggio o condividi un file.",
    );
    await expect(page.locator(".conversation-prompts")).toHaveCount(0);
    const posted: string[] = [];
    page.on("request", (request) => {
      if (request.method() === "POST" && request.url().endsWith("/commands")) {
        const command = request.postDataJSON()?.command;
        if (
          command?.type === "message.send" ||
          command?.type === "message.sendGroup"
        )
          posted.push(command.content);
      }
    });
    const editor = page.getByRole("textbox", {
      name: "Messaggio",
      exact: true,
    });
    const { toggle, setup, option } = composerDelivery(page);
    const popup = page.getByRole("dialog", {
      name: "AI da collegare",
      exact: true,
    });
    await editor.tap();
    await toggle.tap();
    await setup.tap();
    await expect(popup).toContainText("La chat funziona anche senza AI");
    await popup.getByRole("button", { name: "Chiudi" }).tap();
    await editor.fill("Il gruppo può già scrivere.");
    await page.getByRole("button", { name: "Invia", exact: true }).tap();
    await expect(guest.locator(".messages")).toContainText(
      "Il gruppo può già scrivere.",
    );

    await guest
      .getByRole("textbox", { name: "Messaggio", exact: true })
      .click();
    const guestDelivery = composerDelivery(guest);
    await guestDelivery.toggle.click();
    await guestDelivery.setup.click();
    const guestPrompt = guest.getByRole("dialog", {
      name: "AI da collegare",
      exact: true,
    });
    await expect(guestPrompt).toContainText("Solo chi ha creato lo spazio");
    await guestPrompt
      .getByRole("button", { name: "Apri impostazioni dello spazio" })
      .click();
    await expect(
      guest.getByLabel("Modello o agente", { exact: true }),
    ).toBeDisabled();
    await guest
      .getByRole("dialog")
      .getByRole("button", { name: "Chiudi" })
      .click();

    await editor.fill("Una domanda ancora in bozza");
    await toggle.tap();
    await setup.tap();
    await popup.getByRole("button", { name: "Scegli modello o agente" }).tap();
    const settings = page.getByRole("dialog", { name: "Configura Emme" });
    const selector = settings.getByLabel("Modello o agente", { exact: true });
    await expect(selector).toBeInViewport();
    await selector.selectOption("test-agent");
    await settings.getByRole("button", { name: "Salva impostazioni" }).tap();
    await expect(settings.getByRole("status")).toHaveText(
      "Impostazioni salvate.",
    );
    await settings.getByRole("button", { name: "Chiudi" }).tap();
    await editor.tap();
    await expect(editor).toHaveValue("Una domanda ancora in bozza");
    await toggle.tap();
    await expect(option("Coinvolgi Emme")).toBeEnabled();
    await expect(setup).toHaveCount(0);
    expect(posted).toEqual(["Il gruppo può già scrivere."]);
  } finally {
    await guest.close();
  }
});

test.describe("Short desktop window", () => {
  test.use({
    viewport: { width: 390, height: 440 },
    isMobile: false,
    hasTouch: false,
  });
  test("the send controls stay above the window edge as a multiline draft grows", async ({
    page,
  }) => {
    await register(page, "Adele", crypto.randomUUID() + "@example.test");
    const name = "Studio finestra bassa";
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
    const workspace = new URL(page.url()).searchParams.get("workspace");
    const history = Array.from(
      { length: 35 },
      (_, i) => `Punto di discussione ${i + 1}`,
    ).join("\n");
    const seed = await page.request.post(
      `/api/v1/workspaces/${workspace}/commands`,
      {
        headers: { Origin: new URL(page.url()).origin },
        data: {
          commandId: crypto.randomUUID(),
          command: { type: "message.send", content: history },
        },
      },
    );
    expect(seed.ok()).toBeTruthy();
    await expect(page.locator(".messages")).toContainText(
      "Punto di discussione 35",
    );
    const form = page.locator(".conversation-composer");
    const editor = form.getByRole("textbox", { name: "Messaggio" });
    await editor.fill(
      "Prima della prova voglio verificare il testo della domanda.\nChe ne pensate?",
    );
    const { submit: send, toggle, option } = composerDelivery(page);
    await toggle.press("Enter");
    await expect(option("Invia")).toBeFocused();
    await page.keyboard.press("ArrowDown");
    await expect(option("Coinvolgi Emme")).toBeFocused();
    await expect(option("Coinvolgi Emme")).toBeInViewport({ ratio: 1 });
    await page.keyboard.press("Escape");
    await expect(option("Coinvolgi Emme")).toBeHidden();
    await expect(toggle).toBeFocused();
    await expect(send).toHaveAccessibleName("Invia");
    const sendBox = (await send.boundingBox())!;
    const toggleBox = (await toggle.boundingBox())!;
    expect(sendBox.x + sendBox.width).toBeLessThanOrEqual(toggleBox.x + 1);
    expect(Math.abs(sendBox.y - toggleBox.y)).toBeLessThan(6);
    for (const control of [send, toggle]) {
      await expect(control).toBeInViewport({ ratio: 1 });
      expect(
        await control.evaluate((el) => {
          const box = el.getBoundingClientRect();
          return el.contains(
            document.elementFromPoint(
              box.x + box.width / 2,
              box.y + box.height / 2,
            ),
          );
        }),
      ).toBe(true);
    }
    await send.click();
    await expect(editor).toHaveValue("");
    await expect(page.locator(".messages")).toContainText("Che ne pensate?");
  });
});
