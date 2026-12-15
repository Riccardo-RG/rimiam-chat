import { expect, type Page } from "@playwright/test";
import axe from "axe-core";

declare global {
  interface Window {
    axe: typeof axe;
  }
}

export async function scan(page: Page, screen: string) {
  if (!(await page.evaluate(() => "axe" in window)))
    await page.addScriptTag({ content: axe.source });
  const violations = await page.evaluate(async () => {
    const result = await window.axe.run(document, {
      runOnly: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"],
      rules: { "label-content-name-mismatch": { enabled: true } },
      resultTypes: ["violations"],
    });
    return result.violations.flatMap((rule) =>
      rule.nodes.map((node) => ({
        rule: rule.id,
        element: node.target.join(" "),
        reason: node.failureSummary,
      })),
    );
  });
  expect.soft(violations, screen).toEqual([]);
  expect
    .soft(
      await page.evaluate(
        () =>
          document.documentElement.scrollWidth -
          document.documentElement.clientWidth,
      ),
      `Horizontal page overflow: ${screen}`,
    )
    .toBeLessThanOrEqual(1);
}
