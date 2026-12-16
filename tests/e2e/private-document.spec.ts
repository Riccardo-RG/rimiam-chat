import { expect, test } from "@playwright/test";
import {
  openWithSession,
  composerDelivery,
  fillWorkspaceName,
  register,
  joinTestWorkspace,
  openMessageComposer,
  openWorkspacePanel,
} from "./helpers";

test("document requests follow personal and space aliases without capturing a human namesake", async ({
  page,
  browser,
}) => {
  test.skip(
    process.env.MIRIAM_E2E_CONSULTATION_MODEL !== "true",
    "Requires the local deterministic model endpoint",
  );
  const peer = await browser.newPage();
  try {
    await register(page, "Nora", crypto.randomUUID() + "@example.test");
    const workspace = "Prove alias";
    await fillWorkspaceName(page, workspace);
    await page
      .getByRole("button", { name: "Crea spazio", exact: true })
      .click();
    await expect(page.getByRole("heading", { name: workspace })).toBeVisible();
    await joinTestWorkspace(page, peer, workspace, "Miriam Rossi");
    const space = new URL(page.url()).searchParams.get("workspace")!;
    await openWithSession(page, "/");
    const personal = page.getByRole("region", {
      name: "Personale",
      exact: true,
    });
    await personal.getByRole("button", { name: "Configura Emme" }).click();
    const settings = page.getByRole("dialog", { name: "Configura Emme" });
    for (const [scope, alias] of [
      ["", "Luce"],
      [space, "Luna"],
    ]) {
      if (scope)
        await settings
          .getByLabel("Conversazione da configurare")
          .selectOption(scope);
      const field = settings.getByLabel("Nome dell’assistente");
      await expect(field).toHaveValue("Emme");
      await field.fill(alias);
      await settings
        .getByRole("button", { name: "Salva impostazioni" })
        .click();
      await expect(settings.getByRole("status")).toHaveText(
        "Impostazioni salvate.",
      );
    }
    await settings.getByRole("button", { name: "Chiudi", exact: true }).click();
    const preview = page.getByRole("dialog", {
      name: "Documento personale di Emme",
    });
    const saved = preview.getByText(
      "Salvato nei Documenti personali · Solo tu",
    );
    await personal
      .getByRole("button", { name: "Tu ed Emme", exact: true })
      .click();
    await (
      await openMessageComposer(page)
    ).fill("Ciao @Luce, crea un documento personale");
    await page
      .getByRole("button", { name: "Invia a Luce", exact: true })
      .click();
    await expect(saved).toBeVisible();
    await preview.getByRole("button", { name: "Chiudi", exact: true }).click();
    await openWithSession(page, "/?workspace=" + space);
    const input = await openMessageComposer(page);
    const { submit, toggle, option } = composerDelivery(page);
    await toggle.click();
    await expect(option("Coinvolgi Luna")).toBeEnabled();
    await page.keyboard.press("Escape");
    const hint = page.getByText(
      "Il documento si aprirà in anteprima privata. Potrai condividerlo dopo.",
    );
    await input.fill("@Miriam crea un documento");
    await expect(submit).toHaveAccessibleName("Invia");
    await expect(hint).toHaveCount(0);
    for (const prefix of ["@Emme;", "@RIMIAM:", "Ciao, @Luna,"]) {
      await input.fill(prefix + " crea un documento per il lancio");
      await expect(hint).toBeVisible();
      await expect(submit).toHaveAccessibleName("Coinvolgi Luna");
    }
    const request = page.waitForRequest(
      (req) => req.method() === "POST" && req.url().endsWith("/consultation"),
    );
    await submit.click();
    await expect(saved).toBeVisible();
    expect((await request).postDataJSON()).toMatchObject({
      action: "document",
      question: "crea un documento per il lancio",
    });
    const url = await preview
      .getByRole("link", { name: "Scarica Markdown" })
      .getAttribute("href");
    expect((await peer.request.get(url!)).status()).toBe(403);
    await expect(peer.locator(".messages")).not.toContainText(
      "crea un documento",
    );
    await expect(peer.locator(".messages")).not.toContainText(
      "Piano di lancio.md",
    );
  } finally {
    await peer.close();
  }
});

test("attiva la generazione personale e pubblica il documento nello spazio solo dopo aver letto l’anteprima", async ({
  page,
  browser,
}) => {
  test.skip(
    process.env.MIRIAM_E2E_CONSULTATION_MODEL !== "true",
    "Requires the local deterministic model endpoint",
  );
  const peer = await browser.newPage(),
    workspace = "Lancio " + crypto.randomUUID().slice(0, 8);
  try {
    await register(
      page,
      "Nora",
      "doc-" + crypto.randomUUID() + "@example.test",
    );
    await fillWorkspaceName(page, workspace);
    await page
      .getByRole("button", { name: "Crea spazio", exact: true })
      .click();
    await expect(
      page.getByRole("heading", { name: workspace, exact: true }),
    ).toBeVisible();
    await joinTestWorkspace(page, peer, workspace, "Matteo");
    await (
      await openMessageComposer(page)
    ).fill("@Emme crea un documento per il lancio");
    await expect(
      page.getByText(
        "Il documento si aprirà in anteprima privata. Potrai condividerlo dopo.",
      ),
    ).toBeVisible();
    await page
      .getByRole("button", { name: "Coinvolgi Emme", exact: true })
      .click();
    const preview = page.getByRole("dialog", {
      name: "Documento personale di Emme",
    });
    await expect(
      preview.getByRole("heading", { name: "Anteprima del documento" }),
    ).toBeVisible();
    await expect(
      preview.getByText("Salvato nei Documenti personali · Solo tu"),
    ).toBeVisible();
    const download = preview.getByRole("link", { name: "Scarica Markdown" });
    const privateUrl = await download.getAttribute("href");
    expect(await (await page.request.get(privateUrl!)).text()).toContain(
      "Invitiamo due tester",
    );
    expect((await peer.request.get(privateUrl!)).status()).toBe(403);
    const publicMsg = peer
      .locator(".messages")
      .getByRole("article")
      .filter({ hasText: "Piano di lancio.md" });
    await expect(publicMsg).toHaveCount(0);
    await preview
      .getByRole("button", { name: "Condividi in " + workspace, exact: true })
      .click();
    await expect(publicMsg).toHaveCount(1);
    await preview.getByRole("button", { name: "Chiudi", exact: true }).click();
    await openWorkspacePanel(peer, "artifacts", { dock: false });
    await expect(
      peer.getByRole("button", {
        name: "Apri Piano di lancio.md",
        exact: true,
      }),
    ).toBeVisible();
    const peerCollection = peer.getByRole("dialog", {
      name: "Condivisi",
      exact: true,
    });
    const peerFile = peerCollection.getByRole("button", {
      name: "Apri Piano di lancio.md",
      exact: true,
    });
    await peerCollection
      .getByRole("button", { name: "Rimuovi Piano di lancio.md", exact: true })
      .click();
    await expect(
      peerCollection.getByRole("button", {
        name: "Nascondi su questo dispositivo",
      }),
    ).toBeVisible();
    await expect(
      peerCollection.getByRole("button", { name: "Rimuovi per tutti" }),
    ).toHaveCount(0);
    await peerCollection
      .getByRole("button", { name: "Annulla", exact: true })
      .click();
    await openWorkspacePanel(page, "artifacts", { dock: false });
    const collection = page.getByRole("dialog", {
      name: "Condivisi",
      exact: true,
    });
    await collection
      .getByRole("button", { name: "Rimuovi Piano di lancio.md", exact: true })
      .click();
    page.once("dialog", (d) => d.accept());
    await collection
      .getByRole("button", { name: "Rimuovi per tutti", exact: true })
      .click();
    await expect(peerFile).toHaveCount(0);
    expect(await (await page.request.get(privateUrl!)).text()).toContain(
      "Invitiamo due tester",
    );
    expect((await peer.request.get(privateUrl!)).status()).toBe(403);
    await collection.getByText("File ritirati", { exact: true }).click();
    page.once("dialog", (d) => d.accept());
    await collection
      .getByRole("button", { name: "Ripristina file", exact: true })
      .click();
    await expect(peerFile).toBeVisible();
    await openWithSession(page, "/");
    await page
      .getByRole("region", { name: "Personale", exact: true })
      .getByRole("button", { name: "Documenti", exact: true })
      .click();
    await page
      .getByRole("region", { name: "Documenti personali", exact: true })
      .getByRole("button", { name: "Apri Piano di lancio.md", exact: true })
      .click();
    const saved = page.getByRole("dialog", { name: "Piano di lancio.md" });
    await expect(
      saved.getByRole("link", { name: "Scarica originale" }),
    ).toHaveAttribute("href", privateUrl!);
    await expect(
      saved.getByRole("button", {
        name: "Condividi in " + workspace,
        exact: true,
      }),
    ).toBeVisible();
  } finally {
    await peer.close();
  }
});
