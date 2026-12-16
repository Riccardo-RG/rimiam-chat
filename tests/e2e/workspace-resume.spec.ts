import { expect, test } from "@playwright/test";
import {
  register,
  fillWorkspaceName,
  openMessageComposer,
  reloadWithSession,
  typeNewDraft,
} from "./helpers";

test("one opening snapshot, one Home read and safe recovery from a damaged local draft", async ({
  page,
}) => {
  const failures: string[] = [];
  page.on("pageerror", (e) => failures.push(e.name));
  await register(page, "Lia", `lia-${crypto.randomUUID()}@example.test`);
  let homeReads = 0,
    snapshots = 0;
  page.on("request", (request) => {
    if (request.method() !== "GET") return;
    const path = new URL(request.url()).pathname;
    if (path === "/api/workspaces") homeReads++;
    if (/^\/api\/workspaces\/[a-f0-9-]+$/.test(path)) snapshots++;
  });
  await reloadWithSession(page);
  await fillWorkspaceName(page, "Le mie bozze");
  expect.soft(homeReads).toBe(1);
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  const message = await openMessageComposer(page);
  await typeNewDraft(message, "La riunione del gruppo");
  await expect(page.locator(".connection-notice")).toBeHidden();
  const key = await page.evaluate(() =>
    Object.keys(sessionStorage).find(
      (key) => key.startsWith("rimiam-draft:") && key.endsWith(":message"),
    ),
  );
  expect(key).toBeTruthy();
  expect.soft(snapshots).toBe(1);
  await page.evaluate((key) => {
    const prefix = key.slice(0, -8);
    sessionStorage.setItem(prefix + ":mentions", "null");
    sessionStorage.setItem(
      prefix + ":reference",
      JSON.stringify({ title: "incompleto" }),
    );
  }, key!);
  await reloadWithSession(page);
  await expect(message).toHaveValue("La riunione del gruppo", {
    timeout: 5000,
  });
  await page.evaluate((key) => sessionStorage.setItem(key, "null"), key!);
  await reloadWithSession(page);
  await expect(message).toHaveValue("", { timeout: 5000 });
  await typeNewDraft(message, "Riparto da qui");
  expect(
    await page.evaluate(
      (key) => JSON.parse(sessionStorage.getItem(key) ?? "null")?.text,
      key!,
    ),
  ).toBe("Riparto da qui");
  await reloadWithSession(page);
  await expect(message).toHaveValue("Riparto da qui");
  expect(failures).toEqual([]);
});
