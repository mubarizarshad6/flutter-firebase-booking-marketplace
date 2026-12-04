import { expect, test, type Page } from '@playwright/test';
import { join } from 'node:path';

/**
 * Both sides of a booking, end to end, in demo mode:
 * a customer finds a cleaner, picks a time and authorises a hold; the cleaner
 * sees the request with earnings after fees and accepts; the customer is
 * confirmed. Also covers chat, reviews, payouts and dark mode.
 *
 * With CAPTURE=1 it writes the README screenshots to docs/screenshots.
 */

const shots = join(import.meta.dirname, '..', 'docs', 'screenshots');

/** clear: wait for notification banners from earlier steps to go away first. */
async function shot(page: Page, name: string, options: { clear?: boolean } = {}) {
  if (!process.env.CAPTURE) return;
  await page.mouse.move(2, 2); // no hover tooltips in the pictures
  await page.waitForTimeout(options.clear ? 4800 : 700);
  await page.screenshot({ path: join(shots, `${name}.png`) });
}

const button = (page: Page, name: string | RegExp) => page.getByRole('button', { name }).first();
/** Text a user can see, whether Flutter exposes it as text or as a node's accessible name. */
const seen = (page: Page, text: string) => page.getByText(text).or(page.locator(`[aria-label*="${text.replaceAll('"', '\\"')}"]`)).first();
/** Flutter's text fields listen to key events, so type like a user instead of fill(). */
async function typeInto(page: Page, field: ReturnType<Page['getByRole']>, text: string) {
  await field.click();
  await page.keyboard.type(text, { delay: 5 });
}
const tab = (page: Page, name: RegExp) => page.getByRole('tab', { name });
/**
 * The app's own back button, as a user would use it (browser history follows
 * URLs, not the navigation stack). Dispatched directly because an incoming
 * notification banner can keep the page "animating" for Playwright's checks.
 */
const back = async (page: Page) => {
  await page.getByRole('button', { name: 'Back', exact: true }).last().dispatchEvent('click');
  await page.waitForTimeout(500);
};

async function switchRole(page: Page, role: 'Customer' | 'Pro') {
  await tab(page, /Account/).click();
  await page.getByRole('radio', { name: role }).or(page.getByRole('button', { name: role, exact: true })).first().click();
  await expect(page.getByRole('heading', { name: role === 'Pro' ? 'Your jobs' : 'Book a local pro' })).toBeVisible();
}

test('a booking from both sides', async ({ page }) => {
  const errors: string[] = [];
  page.on('pageerror', (e) => errors.push(e.message));

  await page.goto('/');
  await expect(page.getByRole('heading', { name: 'Book a local pro' })).toBeVisible();
  await shot(page, 'discover');

  // Customer: choose Rosa and a service.
  await button(page, /Rosa Delgado/).click();
  await expect(page.getByRole('heading', { name: 'Services' })).toBeVisible();
  await page.getByRole('radio', { name: /Deep clean/ }).click();
  await shot(page, 'pro-profile');
  await button(page, 'Choose a time for deep clean').click();

  // Pick the second day on the slot board, then its first time.
  const days = page.getByRole('button', { name: /times open$/ });
  await expect(days.first()).toBeVisible();
  await days.nth(1).click();
  await page.getByRole('button', { name: /^\d{1,2}:\d{2} (AM|PM)$/ }).first().click();
  await expect(button(page, /^Request booking and hold \$240\.00$/)).toBeEnabled();
  await shot(page, 'slot-board');

  await button(page, /^Request booking and hold/).click();
  await expect(seen(page, 'Hold $240.00')).toBeVisible();
  await shot(page, 'card-hold');
  await button(page, 'Authorise $240.00').click();
  await expect(seen(page, 'Waiting for Rosa to confirm')).toBeVisible();
  await shot(page, 'booking-requested');
  await back(page);

  // Pro: the request is waiting, with earnings after the 10% fee.
  await switchRole(page, 'Pro');
  await expect(seen(page, '2 new requests')).toBeVisible();
  await shot(page, 'pro-home', { clear: true });
  await button(page, /Dana Whitfield/).click();
  await expect(seen(page, 'You will receive')).toBeVisible();
  await expect(seen(page, '$216.00')).toBeVisible();
  await shot(page, 'pro-request');
  await button(page, 'Accept booking').click();
  await expect(seen(page, 'Confirmed')).toBeVisible();
  await back(page);

  await tab(page, /Account/).click();
  await page.mouse.move(200, 500);
  await page.mouse.wheel(0, 500);
  await expect(seen(page, 'Stripe account active')).toBeVisible();
  await shot(page, 'pro-payouts');

  // Customer again: the booking is confirmed.
  await switchRole(page, 'Customer');
  await tab(page, /Bookings/).click();
  await expect(page.getByRole('tab', { name: /Upcoming \(2\)/ })).toBeVisible();
  await shot(page, 'bookings', { clear: true });

  // Chat with Marcus about the TV job.
  await button(page, /Marcus Bell/).click();
  await button(page, /Message Marcus/).click();
  await expect(seen(page, 'Do you want the cables hidden in the wall or in a raceway?')).toBeVisible();
  await typeInto(page, page.getByRole('textbox', { name: 'Message' }), 'Perfect. The gate code is 4471.');
  await button(page, 'Send').click();
  await expect(seen(page, 'Perfect. The gate code is 4471.')).toBeVisible();
  await shot(page, 'chat', { clear: true });
  await back(page);
  await back(page);

  // Review the finished clean.
  await page.getByRole('tab', { name: 'Past' }).click();
  await button(page, /Rosa Delgado/).click();
  await button(page, '5 stars').click();
  await typeInto(page, page.getByRole('textbox', { name: /What went well/ }), 'Spotless kitchen and on time. Booking again next month.');
  await shot(page, 'review', { clear: true });
  await button(page, 'Post review').click();
  await expect(seen(page, 'Thanks for your review')).toBeVisible();
  await back(page);

  await page.emulateMedia({ colorScheme: 'dark' });
  await tab(page, /Discover/).click();
  await shot(page, 'discover-dark', { clear: true });

  expect(errors).toEqual([]);
});
