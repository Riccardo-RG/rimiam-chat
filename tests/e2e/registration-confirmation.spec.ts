import { expect, test } from "@playwright/test";
import { openWithSession, testAccountMail } from "./helpers";

test("the session helper reserves only a requested rate-limit wait", async ({
  page,
}, info) => {
  const initial = info.timeout;
  await page.route(
    "**/api/auth/get-session",
    (route) =>
      route.fulfill({
        status: 429,
        headers: { "Retry-After": "1" },
        json: { code: "TOO_MANY_REQUESTS" },
      }),
    { times: 1 },
  );
  expect(await openWithSession(page, "/")).toEqual({ rateLimited: true });
  expect(info.timeout).toBe(initial + 1000);
  expect(await openWithSession(page, "/")).toEqual({ rateLimited: false });
  expect(info.timeout).toBe(initial + 1000);
});

test("a confirmed registration stays visible while a limited session read recovers, without resubmitting", async ({
  page,
}) => {
  test.setTimeout(180000);
  const email = `receipt-${crypto.randomUUID()}@example.test`;
  let submitted = 0;
  let signupRequests = 0;
  page.on("request", (request) => {
    if (new URL(request.url()).pathname === "/api/auth/sign-up/email")
      signupRequests++;
  });
  let limited = false;
  let unblock!: () => void;
  const resumed = new Promise<void>((resolve) => {
    unblock = resolve;
  });
  page.on("response", (response) => {
    if (
      response.ok() &&
      new URL(response.url()).pathname === "/api/auth/sign-up/email"
    )
      submitted++;
  });
  await page.route("**/api/auth/get-session", async (route) => {
    if (!submitted) return route.continue();
    if (!limited) {
      limited = true;
      return route.fulfill({
        status: 429,
        headers: { "Retry-After": "1" },
        json: { code: "TOO_MANY_REQUESTS" },
      });
    }
    await resumed;
    return route.continue();
  });
  try {
    await openWithSession(page, "/");
    await page
      .getByRole("button", { name: "Crea un account", exact: true })
      .click();
    await page.getByLabel("Nome", { exact: true }).fill("Elia");
    await page.getByLabel("Email", { exact: true }).fill(email);
    await page
      .getByLabel("Password", { exact: true })
      .fill("Local-test-password-2026!");
    const throttled = page.waitForResponse(
      (r) =>
        r.status() === 429 &&
        new URL(r.url()).pathname === "/api/auth/get-session",
    );
    async function submit() {
      const [response] = await Promise.all([
        page.waitForResponse(
          (r) => new URL(r.url()).pathname === "/api/auth/sign-up/email",
        ),
        page.getByRole("button", { name: "Registrati", exact: true }).click(),
      ]);
      return response;
    }
    let response = await submit();
    if (response.status() === 429) {
      const headers = response.headers();
      const seconds = Number(
        headers["x-retry-after"] ?? headers["retry-after"] ?? 60,
      );
      await new Promise((resolve) => setTimeout(resolve, (seconds + 1) * 1000));
      response = await submit();
    }
    expect(response.ok()).toBe(true);
    const requestsAtConfirmation = signupRequests;
    await throttled;
    await expect(page.getByRole("textbox")).toHaveCount(0);
    await expect(page.getByRole("status")).toContainText(
      "Controlla la tua email",
    );
    await expect(page.getByText(email, { exact: true })).toHaveCount(0);
    const recovered = page.waitForResponse(
      (r) => r.ok() && new URL(r.url()).pathname === "/api/auth/get-session",
    );
    unblock();
    await recovered;
    await expect(
      page.getByRole("button", { name: "Accedi", exact: true }),
    ).toBeVisible();
    await expect(page.getByRole("status")).toContainText(
      "Controlla la tua email",
    );
    expect(submitted).toBe(1);
    expect(signupRequests).toBe(requestsAtConfirmation);
    const mail = await testAccountMail(page, email, "verification");
    await openWithSession(page, mail.link, email);
    await expect(
      page.getByRole("heading", { name: "I tuoi spazi", exact: true }),
    ).toBeVisible();
    await expect(
      page.getByText("Controlla la tua email", { exact: false }),
    ).toHaveCount(0);
  } finally {
    unblock();
  }
});
