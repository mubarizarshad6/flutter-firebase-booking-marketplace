import { expect, test, type Locator, type Page } from '@playwright/test';

/**
 * Records the README demo (docs/media/demo.webm, turned into demo.gif by
 * scripts/readme_media.py). Runs only with RECORD=1:
 *
 *   RECORD=1 npx playwright test demo.spec.ts
 *
 * A dot marks each tap, because a screen recording does not show the pointer.
 */
test.skip(!process.env.RECORD, 'records the README demo only when RECORD=1');
test.use({ video: { mode: 'on', size: { width: 400, height: 860 } }, deviceScaleFactor: 1 });

async function tap(page: Page, target: Locator) {
  const box = await target.boundingBox();
  if (box) {
    const x = box.x + box.width / 2;
    const y = box.y + box.height / 2;
    await page.evaluate(([x, y]) => {
      const dot = document.createElement('div');
      dot.style.cssText =
        `position:fixed;left:${x - 18}px;top:${y - 18}px;width:36px;height:36px;border-radius:50%;` +
        'background:rgba(30,91,79,.35);border:2px solid rgba(30,91,79,.8);z-index:99999;pointer-events:none;' +
        'transition:transform .45s ease-out,opacity .45s ease-out';
      document.body.appendChild(dot);
      requestAnimationFrame(() => requestAnimationFrame(() => {
        dot.style.transform = 'scale(1.6)';
        dot.style.opacity = '0';
      }));
      setTimeout(() => dot.remove(), 600);
    }, [x, y]);
    await page.waitForTimeout(250);
  }
  await target.click();
}

test('README demo: book and hold a card', async ({ page }) => {
  await page.goto('/');
  await expect(page.getByRole('heading', { name: 'Book a local pro' })).toBeVisible();
  await page.waitForTimeout(1400);

  await tap(page, page.getByRole('button', { name: /Rosa Delgado/ }).first());
  await expect(page.getByRole('heading', { name: 'Services' })).toBeVisible();
  await page.waitForTimeout(1000);
  await tap(page, page.getByRole('radio', { name: /Deep clean/ }));
  await page.waitForTimeout(700);
  await tap(page, page.getByRole('button', { name: 'Choose a time for deep clean' }));

  const days = page.getByRole('button', { name: /times open$/ });
  await expect(days.first()).toBeVisible();
  await page.waitForTimeout(900);
  await tap(page, days.nth(1));
  await page.waitForTimeout(700);
  await tap(page, page.getByRole('button', { name: /^\d{1,2}:\d{2} (AM|PM)$/ }).first());
  await page.waitForTimeout(1100);

  await tap(page, page.getByRole('button', { name: /^Request booking and hold/ }).first());
  await expect(page.getByText('Hold $240.00').or(page.locator('[aria-label*="Hold $240.00"]')).first()).toBeVisible();
  await page.waitForTimeout(1300);
  await tap(page, page.getByRole('button', { name: 'Authorise $240.00' }).first());
  await expect(page.getByText('Waiting for Rosa to confirm').or(page.locator('[aria-label*="Waiting for Rosa to confirm"]')).first()).toBeVisible();
  await page.waitForTimeout(2600);
});
