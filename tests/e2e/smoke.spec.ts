import { test, expect } from '@playwright/test'

test('بيتّنا يفتح بالبيانات المحلية حتى في وضع الطيران', async ({ page, context }) => {
  await page.goto('/')
  await expect(page.getByText('بيتنا مع بعض')).toBeVisible()
  await context.setOffline(true)
  await page.reload()
  await expect(page.getByText('رصيد خزينة البيت')).toBeVisible()
  await page.getByRole('link', { name: 'إضافة' }).click()
  await expect(page.getByText('سجّل مصروف')).toBeVisible()
})
