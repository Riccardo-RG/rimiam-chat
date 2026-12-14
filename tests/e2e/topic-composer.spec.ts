import { expect, test } from "@playwright/test";
import {
  fillWorkspaceName,
  messageComposer,
  openWorkspacePanel,
  register,
} from "./helpers";

test("editing a draft before moving it into or out of a topic keeps its text and chosen recipient", async ({
  page,
}) => {
  await register(page, "Ada", `topic-${crypto.randomUUID()}@example.test`);
  await fillWorkspaceName(page, "Redazione");
  await page
    .getByLabel("Modello o agente dello spazio")
    .selectOption("test-agent");
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  const editor = messageComposer(page);
  const button = (name: string) =>
    page.getByRole("button", { name, exact: true });
  const group = button("Gruppo");
  const assistant = button("Chiedi a Emme");
  const send = button("Invia");

  // The text alone would address Emme. Only an explicit group choice overrides it.
  await editor.click();
  await expect(editor).toBeFocused();
  await editor.pressSequentially("Emme è disponibile?");
  await expect(editor).toHaveValue("Emme è disponibile?");
  await expect(assistant).toHaveAttribute("aria-pressed", "true");
  await group.click();
  await openWorkspacePanel(page, "attention", { dock: false });
  await page
    .getByText("Argomenti della conversazione", { exact: true })
    .click();
  await page.getByLabel("Un nuovo argomento").fill("Prove sul telefono");
  await button("Crea argomento").click();
  await page
    .locator("summary")
    .filter({ hasText: "Prove sul telefono · Attivo" })
    .click();
  await button("Apri la conversazione di questo argomento").click();

  const useInTopic = button("Usa la bozza in questo argomento");
  await expect(useInTopic).toBeVisible();
  await expect(editor).toHaveValue("Emme è disponibile?");
  const note = "Emme è disponibile oggi?";
  await editor.fill(note);
  await expect(send).toBeDisabled();
  await useInTopic.click();
  await expect(editor).toHaveValue(note);
  await expect(group).toHaveAttribute("aria-pressed", "true");
  const posted = page.waitForRequest(
    (request) =>
      request.method() === "POST" && request.url().endsWith("/commands"),
  );
  await send.click();
  expect((await posted).postDataJSON().command).toMatchObject({
    type: "message.sendGroup",
    content: note,
    workstreamFocus: { workstreamId: expect.any(String), version: 1 },
  });
  await expect(editor).toHaveValue("");
  await expect(page.getByText(note, { exact: true })).toBeVisible();

  // In the other direction, the question has no automatic assistant prefix.
  await editor.fill("Puoi fare un riepilogo?");
  await assistant.click();
  await expect(assistant).toHaveAttribute("aria-pressed", "true");
  await button("Tutta la conversazione").click();
  const useInChat = button("Usa la bozza nella conversazione completa");
  await expect(useInChat).toBeVisible();
  await expect(editor).toHaveValue("Puoi fare un riepilogo?");
  const question = "Puoi fare un riepilogo breve?";
  await editor.fill(question);
  await expect(send).toBeDisabled();
  await useInChat.click();
  await expect(editor).toHaveValue(question);
  await expect(assistant).toHaveAttribute("aria-pressed", "true");
  await expect(send).toBeEnabled();
});
