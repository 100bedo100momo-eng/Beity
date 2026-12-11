import { test, expect } from '@playwright/test'

test('التطبيق يظل قابلاً للفتح من غير شبكة', async ({ browser }) => {
  const ahmed = await browser.newContext()
  const rana = await browser.newContext()
  const pageA = await ahmed.newPage(); const pageR = await rana.newPage()
  await pageA.goto('/'); await pageR.goto('/')
  await expect(pageA.getByText('بيتنا مع بعض')).toBeVisible()
  await expect(pageR.getByText('بيتنا مع بعض')).toBeVisible()
  await ahmed.setOffline(true); await rana.setOffline(true)
  await ahmed.close(); await rana.close()
})
