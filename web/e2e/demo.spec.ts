import { expect, type Page, test } from '@playwright/test'

async function as(page: Page, persona: string) {
  await page.evaluate((p) => localStorage.setItem('continuity.persona', p), persona)
}

async function runNextStep(page: Page, title: string) {
  const run = page.getByRole('button', { name: `Run: ${title}` })
  await expect(run).toBeEnabled()
  await run.click()
  await expect(page.getByRole('button', { name: /^Run: |Scenario complete/ })).toBeEnabled()
}

test.beforeEach(async ({ page, request }) => {
  await request.post('http://localhost:8000/api/simulation/reset')
  await page.goto('/')
  await as(page, 'halcyon-priya')
  await page.goto('/overview')
})

test('shows the prototype disclosure on every page', async ({ page }) => {
  await expect(page.getByText('Independent prototype.')).toBeVisible()
  await expect(page.getByText('No real money moves.')).toBeVisible()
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
  await page.getByRole('link', { name: 'Duplicate review' }).click()
  const kestrel = page.getByRole('region', { name: /Kestrel Machining/ })
  await expect(kestrel.getByText('Why this was flagged')).toBeVisible()
  await expect(kestrel.getByText(/Both references cite INV2231/)).toBeVisible()
  await kestrel.getByRole('button', { name: 'Yes, this is a duplicate' }).click()
  await expect(kestrel.getByText('Confirmed duplicate')).toBeVisible()

  // Ops sees the same decision immediately and can stop only the original queued wire.
  await page.getByLabel('Viewing as').selectOption('ops-sam')
  await expect(page).toHaveURL(/\/ops$/)
  await page.getByRole('link', { name: 'Halcyon Robotics, Inc.' }).click()
  await page.getByRole('button', { name: 'Cancel queued payment' }).click()
  await page.getByRole('button', { name: 'Confirm: cancel queued payment' }).click()
  await expect(page.getByText('Cancel queued payment')).toHaveCount(0)

  // Back to the customer: no open duplicate for Kestrel remains.
  await page.getByLabel('Viewing as').selectOption('halcyon-priya')
  await page.getByRole('link', { name: 'Duplicate review' }).click()
  await expect(page.getByRole('region', { name: /Kestrel Machining/ }).getByText('Needs review')).toHaveCount(0)
})

test('runs all eight steps to full recovery', async ({ page }) => {
  await page.getByRole('button', { name: /Simulation/ }).click()
  for (const t of ['Partner bank outage', 'Delayed international wire', 'Cancelled payroll drawdown', 'Manual replacement payment', 'Duplicate payment request', 'Partial service restoration', 'Complete service restoration', 'Completed customer recovery']) {
    await runNextStep(page, t)
  }
  await expect(page.getByRole('button', { name: 'Scenario complete' })).toBeDisabled()
  await page.getByRole('button', { name: 'Close simulation panel' }).click()
  await page.getByRole('link', { name: 'Recovery' }).click()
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
  await page.getByLabel('To').selectOption({ label: 'Kestrel Machining Co.' })
  await page.getByLabel('Amount (USD)').fill('48,250.00')
  await page.getByLabel('Memo / invoice reference').fill('INV-2231')
  await page.getByRole('button', { name: /Review and send/ }).click()
  await expect(page.getByText('This may pay the same obligation twice')).toBeVisible()
  await expect(page.getByRole('button', { name: 'Send anyway' })).toBeVisible()
})
