import { test, expect, devices } from "@playwright/test";
import { register, openWithSession } from "./helpers";

test.use({
  contextOptions: async ({ browserName }, provide) => {
    await provide({
      ...(browserName === "webkit"
        ? devices["iPhone 13 Pro"]
        : { viewport: { width: 390, height: 844 }, hasTouch: true }),
      timezoneId: "Europe/Rome",
    });
  },
});

test("a notification opens its original message or the exact group or personal reminder", async ({
  page,
}) => {
  await register(
    page,
    "Anna",
    "notification-" + crypto.randomUUID() + "@example.test",
  );
  const headers = { Origin: new URL(page.url()).origin };
  const session = await (
    await page.request.get("/api/auth/get-session")
  ).json();
  const group = await page.request.post("/api/v1/workspaces", {
    headers,
    data: { name: "Agenda di gruppo", commandId: crypto.randomUUID() },
  });
  expect(group.ok(), await group.text()).toBe(true);
  const { id: groupId } = await group.json();
  const personal = await page.request.post("/api/v1/personal-space", {
    headers,
    data: { expectedActorId: session.user.id },
  });
  expect(personal.ok(), await personal.text()).toBe(true);
  const { id: personalId } = await personal.json();
  async function command(workspace: string, payload: Record<string, unknown>) {
    const response = await page.request.post(
      `/api/v1/workspaces/${workspace}/commands`,
      {
        headers,
        data: { commandId: crypto.randomUUID(), command: payload },
      },
    );
    expect(response.ok(), await response.text()).toBe(true);
    return (await response.json()).result;
  }
  const { messageId } = await command(groupId, {
    type: "message.send",
    content: "Messaggio originale",
  });
  await command(groupId, {
    type: "message.send",
    content: Array(180).fill("Contenuto successivo.").join(" "),
  });
  await openWithSession(page, `/?workspace=${groupId}&message=${messageId}`);
  const original = page.locator(`#source-${messageId}`);
  await expect(original).toBeFocused();
  await expect(original).toBeInViewport();

  // The local day in Italy differs from the UTC day for this occurrence.
  const at = "2033-11-25T23:35:00.000Z";
  for (const workspace of [groupId, personalId]) {
    const title =
      workspace === groupId ? "Consegna del gruppo" : "Nota personale";
    const reminder = {
      type: "followup.create",
      content: title,
      kind: "check",
      remindAt: at,
      timeZone: "Europe/Rome",
      reference: null,
    };
    const { followupId: otherId } = await command(workspace, reminder);
    const { followupId } = await command(workspace, reminder);
    const url = `/?agenda=${workspace}&reminder=${followupId}&version=1&at=${Date.parse(at)}`;
    await openWithSession(page, url);
    const agenda = page.getByRole("region", { name: "Agenda personale" });
    const opened = agenda.locator("details[open]").filter({ hasText: title });
    await expect(
      opened.getByRole("button", { name: "Modifica", exact: true }),
    ).toBeVisible();
    await expect(opened.locator("time")).toHaveAttribute("datetime", at);
    await expect(opened.locator("summary")).toBeFocused();
    const action = page.waitForRequest(
      (request) =>
        request.method() === "POST" &&
        request.url().endsWith(`/workspaces/${workspace}/commands`),
    );
    await opened
      .getByRole("button", {
        name: workspace === groupId ? "Nascondi per me" : "Archivia",
        exact: true,
      })
      .click();
    expect((await action).postDataJSON().command).toMatchObject({
      type: "followup.occurrence",
      followupId,
      scheduledAt: at,
      expectedVersion: 1,
    });
    await expect(agenda.getByRole("status")).toHaveText(
      "Questa scadenza non è più disponibile.",
    );
    await openWithSession(page, url.replace(followupId, otherId));
    await expect(
      opened.getByRole("button", { name: "Modifica", exact: true }),
    ).toBeVisible();
    await openWithSession(
      page,
      url.replace(followupId, otherId).replace("version=1", "version=2"),
    );
    await expect(agenda.getByRole("status")).toHaveText(
      "Questa scadenza non è più disponibile.",
    );
    await expect(agenda.getByText(title, { exact: true })).toHaveCount(0);
    await agenda.getByRole("button", { name: "Apri agenda" }).click();
    await expect(
      agenda.getByRole("button", { name: "Oggi", exact: true }),
    ).toBeVisible();
  }
});
