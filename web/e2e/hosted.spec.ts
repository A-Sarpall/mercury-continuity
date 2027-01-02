import { expect, type Browser, type Page, test } from '@playwright/test'

/*
  Checks a deployed public demo (VITE_PUBLIC_DEMO=1): per-visitor worlds, reset, expiry, and the
  full guided scenario. Run with
    HOSTED_URL=https://… HOSTED_API=https://…/api npx playwright test
  Each test creates its own worlds; nothing shared is changed.
*/

const API = process.env.HOSTED_API

const world = (page: Page) => page.evaluate(() => localStorage.getItem('continuity.world'))

async function visitor(browser: Browser, viewport = { width: 1440, height: 1000 }) {
  const ctx = await browser.newContext({ viewport })
  const page = await ctx.newPage()
  return { ctx, page }
}

/** A returning visitor, past the intro, viewing as Priya. */
async function returning(page: Page, path = '/overview') {
  await page.goto('/')
  await page.evaluate(() => {
    localStorage.setItem('continuity.persona', 'halcyon-priya')
    localStorage.setItem('continuity.introSeen', '1')
  })
  await page.goto(path)
  await expect(page.getByRole('button', { name: /Simulation/ })).toBeVisible({ timeout: 150_000 })
}

test('a first-time visitor completes the guided demo, and the double payment is prevented', async ({ page, request }) => {
  await page.goto('/')
  const intro = page.getByRole('dialog')
  await expect(intro.getByText('What happened')).toBeVisible({ timeout: 150_000 })
  await intro.getByRole('button', { name: 'Start the guided demo' }).click()

  const guide = page.getByRole('region', { name: 'Guided demo' })
  // Steps take a few seconds on the free-tier server (up to ~8 s measured), so wait generously.
  const at = (n: number) => expect(page.getByRole('button', { name: new RegExp(`Simulation ${n}/8`) })).toBeVisible({ timeout: 20_000 })
  let step = 1
  await at(step)
  // Advance one scenario step through the guide, and wait until the server has applied it.
  const next = async () => {
    await guide.getByRole('button', { name: /Next:/ }).click()
    await at(++step)
  }
  for (let i = 0; i < 3; i++) await next()

  await guide.getByRole('button', { name: 'Try re-sending the Kestrel invoice' }).click()
  await page.getByRole('button', { name: /Review and send \$48,250\.00/ }).click()
  const dialog = page.getByRole('dialog')
  await expect(dialog.getByText('This may pay the same obligation twice')).toBeVisible()
  await expect(dialog.getByText(/would receive \$96,500\.00 in total/)).toBeVisible()
  await page.getByRole('button', { name: 'Don’t send' }).click()

  await next()
  await guide.getByRole('button', { name: 'Review the flagged duplicates' }).click()
  await page.getByRole('button', { name: 'Yes, this is a duplicate' }).first().click()
  await next()
  await guide.getByRole('button', { name: 'Act as Mercury operations' }).click()
  await page.getByRole('button', { name: 'Cancel queued payment' }).click()
  await page.getByRole('button', { name: 'Confirm: cancel queued payment' }).click()
  await next()
  await next()
  await guide.getByRole('button', { name: 'See the finished checklist' }).click()
  await expect(page.getByText('You are fully recovered')).toBeVisible()
  await expect(page.getByRole('button', { name: /Simulation 8\/8/ })).toBeVisible()

  if (API) {
    const res = await request.get(`${API}/ops/dashboard`, { headers: { 'X-Demo-User': 'ops-jordan', 'X-Demo-World': (await world(page))! } })
    expect((await res.json()).duplicates.prevented).toBe(1)
  }
})

test('two visitors get separate worlds, and reset affects only your own', async ({ browser }) => {
  const a = await visitor(browser)
  const b = await visitor(browser)
  await returning(a.page)
  await returning(b.page)
  expect(await world(a.page)).not.toBe(await world(b.page))

  await a.page.getByRole('button', { name: /Simulation/ }).click()
  await a.page.getByRole('button', { name: 'Run: Partner bank outage' }).click()
  await expect(a.page.getByRole('button', { name: /Simulation 1\/8/ })).toBeVisible()

  await b.page.reload()
  await expect(b.page.getByRole('button', { name: /Simulation 0\/8/ })).toBeVisible()

  await a.page.getByRole('button', { name: 'Reset' }).click()
  await a.page.getByRole('button', { name: 'Confirm reset' }).click()
  await expect(a.page.getByRole('button', { name: /Simulation 0\/8/ })).toBeVisible()
  await a.ctx.close()
  await b.ctx.close()
})

test('an expired world is replaced without the visitor noticing', async ({ page }) => {
  await returning(page)
  const stale = 'f'.repeat(32)
  await page.evaluate((id) => localStorage.setItem('continuity.world', id), stale)
  await page.reload()
  await expect(page.getByRole('button', { name: /Simulation 0\/8/ })).toBeVisible({ timeout: 60_000 })
  await expect(page.getByText('You’re all set', { exact: false }).or(page.getByText('Welcome, Priya'))).toBeVisible()
  const fresh = await world(page)
  expect(fresh).toMatch(/^[0-9a-f]{32}$/)
  expect(fresh).not.toBe(stale)
})

test('phone layout: no sideways scrolling, navigation in a drawer', async ({ browser }) => {
  const { ctx, page } = await visitor(browser, { width: 390, height: 844 })
  await returning(page)
  for (const path of ['/overview', '/transactions', '/recovery']) {
    await page.goto(path)
    await expect(page.getByText(/Independent prototype built for Mercury/)).toBeVisible()
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(390)
  }
  await page.getByRole('button', { name: 'Open navigation' }).click()
  await expect(page.getByRole('link', { name: /Transactions/ }).first()).toBeVisible()
  await ctx.close()
})
