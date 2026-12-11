import { test, expect } from '@playwright/test'

test('جلسة التطبيق والبيانات المحلية لا تعتمد على الشبكة', async ({ page }) => {
  await page.goto('/')
  await page.evaluate(() => localStorage.setItem('baytna-ui', JSON.stringify({ state: { theme: 'dark', digits: 'latin' }, version: 0 })) )
  await page.reload()
  await expect(page.getByText('بيتنا مع بعض')).toBeVisible()
})
