import { expect, test, type Page } from "@playwright/test";
import {
  fillWorkspaceName,
  openAccountMenu,
  openWithSession,
  register,
  testAccountMail,
} from "./helpers";

async function acceptBeta(page: Page) {
  const button = page.getByRole("button", {
    name: "Accetto la regola d’uso della beta",
  });
  await button.click();
  await expect(button).toBeHidden();
}

test("a new account opens its own Home after verification and beta acceptance, even from another account's workspace URL", async ({
  page,
}) => {
  test.setTimeout(150000);
  const suffix = crypto.randomUUID();
  await register(page, "Lia", `owner-${suffix}@example.test`);
  await acceptBeta(page);
  const space = "Collaudo primo ingresso " + suffix;
  await fillWorkspaceName(page, space);
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  await expect(page.getByRole("heading", { name: space })).toBeVisible();
  const previousWorkspace = new URL(page.url());
  const workspaceId = previousWorkspace.searchParams.get("workspace");
  expect(workspaceId).toBeTruthy();
  await openAccountMenu(page);
  await page.getByRole("button", { name: "Esci dall’account" }).click();
  await expect(
    page.getByRole("button", { name: "Accedi", exact: true }),
  ).toBeVisible();
  expect
    .soft(
      new URL(page.url()).search,
      "Signing out leaves the public entry point",
    )
    .toBe("");

  // An old bookmark or a tab reopened after session expiry can still contain this URL.
  const spaceReads: string[] = [];
  page.on("request", (request) => {
    const path = new URL(request.url()).pathname;
    if (path.startsWith(`/api/workspaces/${workspaceId}`))
      spaceReads.push(path);
  });
  await register(
    page,
    "Noa",
    `new-${suffix}@example.test`,
    previousWorkspace.href,
  );
  await acceptBeta(page);
  await expect(
    page.getByRole("heading", { name: "I tuoi spazi", exact: true }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Crea un nuovo spazio", exact: true }),
  ).toBeVisible();
  expect(new URL(page.url()).search).toBe("");
  expect(spaceReads).toEqual([]);
  expect(
    (await page.request.get(`/api/workspaces/${workspaceId}`)).status(),
  ).toBe(403);
});

test("an existing verification email that contains a stale workspace opens Home", async ({
  page,
  baseURL,
}) => {
  await page.setViewportSize({ width: 390, height: 844 });
  const email = `legacy-${crypto.randomUUID()}@example.test`;
  const stale = `/?workspace=${crypto.randomUUID()}`;
  test.setTimeout(150000);
  const signUp = () =>
    page.request.post("/api/auth/sign-up/email", {
      headers: { Origin: baseURL! },
      data: {
        name: "Nora",
        email,
        password: "Local-test-password-2026!",
        callbackURL: stale,
      },
    });
  let registered = await signUp();
  if (registered.status() === 429) {
    const headers = registered.headers();
    const seconds = Number(
      headers["x-retry-after"] ?? headers["retry-after"] ?? 60,
    );
    await new Promise((resolve) => setTimeout(resolve, (seconds + 1) * 1000));
    registered = await signUp();
  }
  await expect(registered).toBeOK();
  const { link } = await testAccountMail(page, email, "verification");
  expect(new URL(link).searchParams.get("callbackURL")).toBe(stale);
  await openWithSession(page, link, email);
  await acceptBeta(page);
  await expect(
    page.getByRole("heading", { name: "I tuoi spazi", exact: true }),
  ).toBeVisible();
  expect(new URL(page.url()).search).toBe("");
});

test("OAuth sends returning members to the requested space and new accounts to Home or their explicit invitation", async ({
  page,
}) => {
  test.skip(
    process.env.MIRIAM_E2E_SIGN_IN !== "true",
    "Requires local test credentials for the OAuth handoff.",
  );
  const workspace = `/?workspace=${crypto.randomUUID()}`;
  const invitation = `/?invite=${"r".repeat(43)}`;
  await page.route("https://accounts.google.com/**", (route) =>
    route.fulfill({ contentType: "text/plain", body: "Test provider handoff" }),
  );
  for (const [destination, newAccount] of [
    [workspace, "/"],
    [invitation, invitation],
  ]) {
    await page.goto(destination);
    await expect(
      page.getByRole("link", { name: "Reinvia verifica email" }),
    ).toHaveAttribute(
      "href",
      `/account/recovery?verify=1&returnTo=${encodeURIComponent(newAccount)}`,
    );
    const sending = page.waitForRequest(
      (request) =>
        new URL(request.url()).pathname === "/api/auth/sign-in/social",
    );
    await page.getByRole("button", { name: "Continua con Google" }).click();
    expect((await sending).postDataJSON()).toMatchObject({
      callbackURL: destination,
      newUserCallbackURL: newAccount,
    });
    await expect(page).toHaveURL(
      (url) => url.hostname === "accounts.google.com",
    );
  }
});

test("a pending personal invitation survives account switching and still requires explicit acceptance", async ({
  page,
  baseURL,
}) => {
  test.setTimeout(150000);
  const suffix = crypto.randomUUID();
  await register(page, "Lia", `invite-owner-${suffix}@example.test`);
  const name = "Invito primo ingresso " + suffix;
  await fillWorkspaceName(page, name);
  await page.getByRole("button", { name: "Crea spazio", exact: true }).click();
  await expect(page.getByRole("heading", { name, exact: true })).toBeVisible();
  const workspace = new URL(page.url()).searchParams.get("workspace");
  const email = `invitee-${suffix}@example.test`;
  const response = await page.request.post(
    `/api/workspaces/${workspace}/commands`,
    {
      headers: { Origin: baseURL! },
      data: {
        commandId: crypto.randomUUID(),
        command: {
          type: "invitation.create",
          email,
          fullHistoryDisclosed: true,
        },
      },
    },
  );
  expect(response.ok()).toBe(true);
  const { token } = await response.json();
  const invitation = `/?invite=${token}`;
  await page.goto(
    `${invitation}&returnTo=${encodeURIComponent(`/?workspace=${workspace}`)}`,
  );
  await page
    .getByRole("button", { name: "Accedi con un altro account", exact: true })
    .click();
  await expect(
    page.getByRole("heading", {
      name: "Accedi per aprire l’invito",
      exact: true,
    }),
  ).toBeVisible();
  expect(new URL(page.url()).search).toBe(invitation.slice(1));
  await register(
    page,
    "Nora",
    email,
    invitation + `&returnTo=${encodeURIComponent(`/?workspace=${workspace}`)}`,
  );
  await acceptBeta(page);
  await expect(
    page.getByRole("heading", { name: `Entra in ${name}`, exact: true }),
  ).toBeVisible();
  expect(
    (await page.request.get(`/api/workspaces/${workspace}`)).status(),
  ).toBe(403);
  await page
    .getByLabel(
      "Accetto esplicitamente di entrare con questa visibilità della storia.",
      { exact: true },
    )
    .check();
  await page
    .getByRole("button", { name: "Accetta invito ed entra", exact: true })
    .click();
  await expect(page.getByRole("heading", { name, exact: true })).toBeVisible();
});
