import { expect, type Page, test } from '@playwright/test'

async function as(page: Page, persona: string) {
  await page.evaluate((p) => {
    localStorage.setItem('continuity.persona', p)
    localStorage.setItem('continuity.introSeen', '1')
  }, persona)
}

/** Switch persona through the account menu in the top bar. */
async function switchPersona(page: Page, name: string) {
  await page.getByRole('button', { name: /Viewing as/ }).click()
  await page.getByRole('menuitemradio', { name: new RegExp(name) }).click()
}

const nav = (page: Page, name: RegExp) => page.getByRole('navigation', { name: 'Primary' }).getByRole('link', { name })

async function runNextStep(page: Page, title: string) {
  const run = page.getByRole('button', { name: `Run: ${title}` })
  await expect(run).toBeEnabled()
  await run.click()
  // Done once this step's button is gone (the next step's, or 'Scenario complete', replaces it).
  await expect(page.getByRole('button', { name: `Run: ${title}` })).toHaveCount(0)
  await expect(page.getByRole('button', { name: /Running…/ })).toHaveCount(0)
}

test.beforeEach(async ({ page, request }) => {
  await request.post('http://localhost:8000/api/simulation/reset')
  await page.goto('/')
  await as(page, 'halcyon-priya')
  await page.goto('/overview')
})

test('shows the prototype disclosure on every page', async ({ page }) => {
  await expect(page.getByText(/Independent prototype built for Mercury • Simulated data/)).toBeVisible()
  await expect(page.getByText(/Not affiliated with or endorsed by Mercury/).filter({ visible: true }).first()).toBeVisible()
  await nav(page, /^Transactions/).click()
  await expect(page.getByText(/Independent prototype built for Mercury/)).toBeVisible()
})

test('flags the duplicate, then a customer decision and an ops action agree across both interfaces', async ({ page }) => {
  await page.getByRole('button', { name: /Simulation/ }).click()
  await runNextStep(page, 'Partner bank outage')
  await expect(page.getByText(/Affects \d+ of your payments/)).toBeVisible()
  for (const t of ['Delayed international wire', 'Cancelled payroll drawdown', 'Manual replacement payment', 'Duplicate payment request']) {
    await runNextStep(page, t)
  }
  await page.getByRole('button', { name: 'Close simulation panel' }).click()

  // Customer: the high-confidence Kestrel match is explained and decidable.
  await nav(page, /^Duplicate review/).click()
  const kestrel = page.getByRole('region', { name: /Kestrel Machining/ })
  await expect(kestrel.getByText('Why this was flagged')).toBeVisible()
  await expect(kestrel.getByText(/Both references cite INV2231/)).toBeVisible()
  await kestrel.getByRole('button', { name: 'Yes, this is a duplicate' }).click()
  await expect(kestrel.getByText('Confirmed duplicate')).toBeVisible()

  // Ops sees the same decision immediately and can stop only the original queued wire.
  await switchPersona(page, 'Sam Whitaker')
  await expect(page).toHaveURL(/\/ops$/)
  await page.getByRole('link', { name: 'Halcyon Robotics, Inc.' }).click()
  await page.getByRole('button', { name: 'Cancel queued payment' }).click()
  await page.getByRole('button', { name: 'Confirm: cancel queued payment' }).click()
  await expect(page.getByText('Cancel queued payment')).toHaveCount(0)

  // Back to the customer: no open duplicate for Kestrel remains.
  await switchPersona(page, 'Priya Raman')
  await nav(page, /^Duplicate review/).click()
  await expect(page.getByRole('region', { name: /Kestrel Machining/ }).getByText('Needs review')).toHaveCount(0)
})

test('runs all eight steps to full recovery', async ({ page }) => {
  await page.getByRole('button', { name: /Simulation/ }).click()
  for (const t of ['Partner bank outage', 'Delayed international wire', 'Cancelled payroll drawdown', 'Manual replacement payment', 'Duplicate payment request', 'Partial service restoration', 'Complete service restoration', 'Completed customer recovery']) {
    await runNextStep(page, t)
  }
  await expect(page.getByRole('button', { name: 'Scenario complete' })).toBeDisabled()
  await page.getByRole('button', { name: 'Close simulation panel' }).click()
  await nav(page, /^Recovery/).click()
  await expect(page.getByText('You are fully recovered')).toBeVisible()
  await expect(page.getByRole('progressbar')).toHaveAttribute('aria-valuenow', '100')
})

test('reset restores the starting state', async ({ page }) => {
  await page.getByRole('button', { name: /Simulation/ }).click()
  await page.getByRole('button', { name: /^Run: / }).click()
  await expect(page.getByRole('button', { name: /Simulation 1\/8/ })).toBeVisible()
  await page.getByRole('button', { name: 'Reset' }).click()
  await page.getByRole('button', { name: 'Confirm reset' }).click()
  await expect(page.getByRole('button', { name: /Simulation 0\/8/ })).toBeVisible()
})

test('a bookkeeper cannot decide duplicates', async ({ page, request }) => {
  for (const s of ['outage', 'intl_delay', 'drawdown_cancelled', 'manual_replacement', 'duplicate_request']) {
    await request.post(`http://localhost:8000/api/simulation/steps/${s}`)
  }
  await as(page, 'halcyon-marcus')
  await page.goto('/duplicates')
  await expect(page.getByText('Only an account admin can confirm or dismiss').first()).toBeVisible()
  await expect(page.getByRole('button', { name: 'Yes, this is a duplicate' })).toHaveCount(0)
})

test('warns before sending a payment that duplicates a queued wire', async ({ page, request }) => {
  await request.post('http://localhost:8000/api/simulation/steps/outage')
  await page.reload()
  await page.getByRole('button', { name: 'Send payment' }).first().click()
  const dialog = page.getByRole('dialog')
  await dialog.getByLabel('To', { exact: true }).selectOption({ label: 'Kestrel Machining Co.' })
  await dialog.getByLabel('Amount (USD)').fill('48,250.00')
  await dialog.getByLabel('Memo / invoice reference').fill('INV-2231')
  await page.getByRole('button', { name: /Review and send/ }).click()
  await expect(page.getByText('This may pay the same obligation twice')).toBeVisible()
  await expect(page.getByRole('button', { name: 'Send anyway' })).toBeVisible()
  // The review shows both payments side by side and what is at risk.
  await expect(dialog.getByText('Original payment')).toBeVisible()
  await expect(dialog.getByText('At risk if both complete')).toBeVisible()
  await expect(dialog.getByText(/would receive \$96,500\.00 in total/)).toBeVisible()
})

test('the guided demo leads a first-time visitor from the outage to a prevented double payment', async ({ page, request }) => {
  const guide = page.getByRole('region', { name: 'Guided demo' })
  const next = async () => {
    const before = await guide.textContent()
    await guide.getByRole('button', { name: /Next:|Start the outage/ }).click()
    await expect(guide).not.toHaveText(before ?? '')
  }
  await expect(guide.getByText(/A partner bank stops processing payments/)).toBeVisible()
  for (let i = 0; i < 4; i++) await next()

  // The centerpiece: the visitor tries to re-send the stuck invoice and is warned before money moves.
  await guide.getByRole('button', { name: 'Try re-sending the Kestrel invoice' }).click()
  await page.getByRole('button', { name: /Review and send \$48,250\.00/ }).click()
  await expect(page.getByText('This may pay the same obligation twice')).toBeVisible()
  await page.getByRole('button', { name: 'Don’t send' }).click()

  await next()
  await guide.getByRole('button', { name: 'Review the flagged duplicates' }).click()
  await expect(page).toHaveURL(/\/duplicates$/)
  await page.getByRole('button', { name: 'Yes, this is a duplicate' }).first().click()

  await next()
  await guide.getByRole('button', { name: 'Act as Mercury operations' }).click()
  await expect(page).toHaveURL(/\/ops\/customers\/halcyon$/)
  await page.getByRole('button', { name: 'Cancel queued payment' }).click()
  await page.getByRole('button', { name: 'Confirm: cancel queued payment' }).click()

  await next()
  await next()
  await guide.getByRole('button', { name: 'See the finished checklist' }).click()
  await expect(page).toHaveURL(/\/recovery$/)
  await expect(page.getByText('You are fully recovered')).toBeVisible()

  const dash = await (await request.get('http://localhost:8000/api/ops/dashboard', { headers: { 'X-Demo-User': 'ops-jordan' } })).json()
  expect(dash.duplicates.prevented).toBe(1)
})

test('a first-time visitor sees what the demo is about and can start it in one click', async ({ page }) => {
  await page.evaluate(() => localStorage.removeItem('continuity.introSeen'))
  await page.reload()
  const intro = page.getByRole('dialog')
  await expect(intro.getByText('What happened')).toBeVisible()
  await expect(intro.getByText(/Choice Financial Group/)).toBeVisible()
  await expect(intro.getByText('What Continuity does')).toBeVisible()
  await intro.getByRole('button', { name: 'Start the guided demo' }).click()
  await expect(page.getByRole('dialog')).toHaveCount(0)
  await expect(page.getByRole('region', { name: 'Guided demo' }).getByText('Partner bank outage')).toBeVisible()
  // Dismissed for good: a reload doesn't show it again.
  await page.reload()
  await expect(page.getByRole('region', { name: 'Guided demo' })).toBeVisible()
  await expect(page.getByRole('dialog')).toHaveCount(0)
})
